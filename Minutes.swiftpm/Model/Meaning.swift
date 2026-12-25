import Accelerate
import AVFoundation
import Foundation
import MinutesCore
import MinutesEngine
import NaturalLanguage
import Observation
import Speech

/// 議事録の行を、意味を表す数の列にして、言いかえでも見つかるようにする。iPadOS の日本語のモデルを使う。
/// 作った数の列はファイルに残し、次からは、新しい議事録と直した議事録の分だけを作る。
public actor MeaningIndex {
    private let folder: URL
    private let model = MeaningModel()
    private var pages: [String: MeaningSearch.Page] = [:]
    private var isRead = false
    /// 今モデルを使っている数。0 になったら片付けて、メモリを空ける。
    private var users = 0

    init(folder: URL = .cachesDirectory.appending(path: "Meaning", directoryHint: .isDirectory)) { self.folder = folder }

    /// 探す前に、足りない分を作っておく。iPadOS のモデルがまだなければ、何もしない。
    public func prepare(_ minutes: [Minutes]) async {
        users += 1
        await update(minutes, fetches: false)
        await leave()
    }

    /// 意味の近い行のある議事録を探す。iPadOS のモデルがまだなければ、取り寄せる。
    public func search(_ query: String, in minutes: [Minutes]) async -> [MeaningSearch.Found] {
        users += 1
        await update(minutes, fetches: true)
        var found: [MeaningSearch.Found] = []
        if !Task.isCancelled, !pages.isEmpty, await model.load(fetches: false), let vector = await model.vectors([query]).first?.vector {
            found = MeaningSearch.best(vector, in: pages)
        }
        await leave()
        return found
    }

    private func leave() async {
        users -= 1
        if users == 0 { await model.rest() }
    }

    /// 足りない議事録の分を、新しい授業から作る。途中でやめても、できた分は残る。
    private func update(_ minutes: [Minutes], fetches: Bool) async {
        if !isRead { read() }
        let lessons = minutes.filter { !MinutesDigest.isDigest($0.id) }, ids = Set(lessons.map(\.id))
        for id in pages.keys where !ids.contains(id) {
            pages[id] = nil
            try? FileManager.default.removeItem(at: file(id))
        }
        let todo = lessons.filter { pages[$0.id]?.body != $0.body }.sorted { $0.date > $1.date }
        guard !todo.isEmpty, await model.load(fetches: fetches) else { return }
        for item in todo where pages[item.id]?.body != item.body {
            guard !Task.isCancelled else { return }
            let lines = MeaningSearch.lines(of: item), made = await model.vectors(lines)
            guard lines.isEmpty || !made.isEmpty else { return }
            let page = MeaningSearch.Page(body: item.body, lines: made.map(\.text), vectors: made.map(\.vector))
            pages[item.id] = page
            write(page, item.id)
        }
    }

    // MARK: ファイル

    private func file(_ id: String) -> URL {
        folder.appending(path: (id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id) + ".plist")
    }

    private func read() {
        isRead = true
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            guard let id = file.deletingPathExtension().lastPathComponent.removingPercentEncoding, let data = try? Data(contentsOf: file) else { continue }
            pages[id] = try? PropertyListDecoder().decode(MeaningSearch.Page.self, from: data)
        }
    }

    private func write(_ page: MeaningSearch.Page, _ id: String) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? encoder.encode(page).write(to: file(id), options: .atomic)
    }
}

/// 文を数の列にする、iPadOS のモデル。1 つの列の中だけで使う。
private final class MeaningModel: @unchecked Sendable {
    private let queue = DispatchQueue(label: "meaning", qos: .userInitiated)
    private var embedding: NLContextualEmbedding?

    /// 使えるようにする
    /// - Parameter fetches: まだ iPad になければ、取り寄せる
    func load(fetches: Bool) async -> Bool {
        if (try? await queue.run { [self] in embedding != nil }) == true { return true }
        guard let found = NLContextualEmbedding(language: .japanese) else { return false }
        if !found.hasAvailableAssets {
            guard fetches, let result = try? await found.requestAssets(), result == .available else { return false }
        }
        let loaded: Void? = try? await queue.run { [self] in
            try found.load()
            embedding = found
        }
        return loaded != nil
    }

    func rest() async { try? await queue.run { [self] in embedding = nil } }

    /// 文ごとの数の列。作れなかった文は除く。
    func vectors(_ texts: [String]) async -> [(text: String, vector: [Float])] {
        let made = try? await queue.run { [self] in
            texts.compactMap { text -> (text: String, vector: [Float])? in embedding.flatMap { MeaningModel.vector(text, $0) }.map { (text: text, vector: $0) } }
        }
        return made ?? []
    }

    /// 言葉ごとの数の列を足したもの
    private static func vector(_ text: String, _ embedding: NLContextualEmbedding) -> [Float]? {
        guard let result = try? embedding.embeddingResult(for: text, language: .japanese) else { return nil }
        var sum: [Double] = []
        result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { (vector: [Double], _: Range<String.Index>) -> Bool in
            sum = sum.isEmpty ? vector : vDSP.add(sum, vector)
            return true
        }
        return sum.isEmpty ? nil : vDSP.doubleToFloat(sum)
    }
}

/// 話して探す。話し終えると、文にして返す。
@MainActor @Observable
public final class VoiceQuery {
    public init() {}

    public private(set) var text = ""
    public private(set) var isListening = false
    /// 話し終えた回数。増えた時に、答えを探す。
    public private(set) var finished = 0
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?

    public func start() async throws {
        guard !isListening else { return }
        guard await AVAudioApplication.requestRecordPermission() else { throw RecorderError.denied }
        let status = await withCheckedContinuation { continuation in SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) } }
        guard status == .authorized, let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP")), recognizer.isAvailable else {
            throw SpeechEngine.Failure.unsupported
        }
        try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement)
        try AVAudioSession.sharedInstance().setActive(true)
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let engine = AVAudioEngine()
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak request] buffer, _ in request?.append(buffer) }
        engine.prepare()
        try engine.start()
        text = ""
        isListening = true
        self.engine = engine
        self.request = request
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let words = result?.bestTranscription.formattedString, ends = (result?.isFinal ?? false) || error != nil
            Task { @MainActor in self?.heard(words, ends: ends) }
        }
    }

    /// 話し終えた。最後まで文にしてから止める。
    public func finish() {
        request?.endAudio()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
    }

    public func stop() {
        guard isListening else { return }
        finish()
        task?.cancel()
        engine = nil
        request = nil
        task = nil
        isListening = false
        finished += 1
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func heard(_ words: String?, ends: Bool) {
        if let words { text = words }
        if ends { stop() }
    }
}
