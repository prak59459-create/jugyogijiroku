import AVFoundation
import NaturalLanguage
import Observation
import Speech

/// 議事録の行を、意味を表す数の列にして、言いかえでも見つかるようにする。iPadOS の日本語のモデルを使う。
@MainActor @Observable
final class MeaningIndex {
    private(set) var isReady = false
    /// 行の目印（「議事録の id|行」）と数の列
    @ObservationIgnored private var items: [MeaningSearch.Item] = []
    /// 作った時の、議事録の本文
    @ObservationIgnored private var made: [String: String] = [:]
    @ObservationIgnored private var running: Task<Void, Never>?

    /// 足りない議事録の分を作る
    func update(_ minutes: [Minutes]) async {
        if let running { await running.value }
        let todo = minutes.filter { made[$0.id] != $0.body && !MinutesDigest.isDigest($0.id) }
        guard !todo.isEmpty else {
            isReady = !items.isEmpty
            return
        }
        let task = Task {
            let new = await MeaningIndex.vectors(of: todo)
            let ids = Set(todo.map(\.id))
            items.removeAll { ids.contains(String($0.key.prefix { $0 != Character("|") })) }
            items += new
            for item in todo { made[item.id] = item.body }
            isReady = !items.isEmpty
        }
        running = task
        await task.value
        running = nil
    }

    /// 意味の近い行。議事録の id と行。
    func search(_ query: String) async -> [(id: String, line: String)] {
        let found = await MeaningIndex.nearest(query, in: items)
        return found.compactMap { item -> (id: String, line: String)? in
            let parts = item.key.split(separator: "|", maxSplits: 1).map(String.init)
            return parts.count == 2 ? (id: parts[0], line: parts[1]) : nil
        }
    }

    private nonisolated static func vectors(of minutes: [Minutes]) async -> [MeaningSearch.Item] {
        guard let embedding = await embedding() else { return [] }
        var items: [MeaningSearch.Item] = []
        for item in minutes {
            let lines = MinutesText.sections(of: item.body).filter { $0.heading != SubjectTemplate.memo }.flatMap(\.lines)
                .map { NoteLine($0).text }.filter { $0.count >= 6 }
            for line in lines {
                if let vector = vector(line, embedding) { items.append(MeaningSearch.Item(key: item.id + "|" + line, vector: vector)) }
            }
        }
        return items
    }

    private nonisolated static func nearest(_ query: String, in items: [MeaningSearch.Item]) async -> [MeaningSearch.Found] {
        guard !items.isEmpty, let embedding = await embedding(), let vector = vector(query, embedding) else { return [] }
        return MeaningSearch.best(vector, in: items)
    }

    private nonisolated static func embedding() async -> NLContextualEmbedding? {
        guard let embedding = NLContextualEmbedding(language: .japanese) else { return nil }
        if !embedding.hasAvailableAssets {
            guard let result = try? await embedding.requestAssets(), result == .available else { return nil }
        }
        do {
            try embedding.load()
            return embedding
        } catch {
            return nil
        }
    }

    /// 言葉ごとの数の列の平均
    private nonisolated static func vector(_ text: String, _ embedding: NLContextualEmbedding) -> [Float]? {
        guard let result = try? embedding.embeddingResult(for: text, language: .japanese) else { return nil }
        var sum: [Double] = [], count = 0
        result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { (vector: [Double], _: Range<String.Index>) -> Bool in
            if sum.isEmpty {
                sum = vector
            } else {
                for index in sum.indices where index < vector.count { sum[index] += vector[index] }
            }
            count += 1
            return true
        }
        return count > 0 ? sum.map { Float($0 / Double(count)) } : nil
    }
}

/// 話して探す。話し終えると、文にして返す。
@MainActor @Observable
final class VoiceQuery {
    private(set) var text = ""
    private(set) var isListening = false
    /// 話し終えた回数。増えた時に、答えを探す。
    private(set) var finished = 0
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?

    func start() async throws {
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
    func finish() {
        request?.endAudio()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
    }

    func stop() {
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
