import AVFoundation
import Foundation
import MinutesEngine

/// 端末内のモデルで、録音全体を文字にする。iPadOS の文字起こしより時間はかかるが、聞き間違いが少ない。
public enum LocalTranscriber {
    public enum Failure: Guided {
        case load(String)
        case memory

        public var errorDescription: String? {
            switch self {
            case .load(let reason): "文字起こしのモデルを読み込めません。\(reason)"
            case .memory: "メモリが足りません。ほかのアプリを閉じてから、文字起こしをやり直してください。"
            }
        }

        public var step: NextStep? { isMemory ? .again : .models }

        public var isMemory: Bool {
            if case .memory = self { true } else { false }
        }
    }

    /// 聞き取った文と、後で同じ所を聞き直すための細かい記録
    public struct Heard: Sendable {
        public var pieces: [SpeechEngine.Piece]
        fileprivate var progress: HaasTranscriber.Progress
    }

    /// もう 1 度聞く時に、先生の声だけを追うためのもの
    public struct Voice: Sendable {
        /// 先生の声の見本にする所。はっきり聞き取れた所から選ぶ。
        public var samples: [Range<Double>]
        /// 前の授業から覚えている声紋
        public var known: [Float]?
        /// 声紋を作るモデル focus.gguf
        public var printer: URL

        public init(samples: [Range<Double>], known: [Float]? = nil, printer: URL) {
            self.samples = samples
            self.known = known
            self.printer = printer
        }
    }

    /// もう 1 度聞いた結果
    public struct Again: Sendable {
        public var heard: Heard
        /// 先生の声だけを追うのに使った声紋。同じ先生の、次の授業でも使える。追っていなければ nil。
        public var print: [Float]?
    }

    /// 途中まで聞いた所を、ファイルに書いておく時の形
    private struct Saved: Codable {
        /// 聞いたモデルのフォルダの名前。違うモデルでは続きから聞けない。
        var model: String
        var progress: HaasTranscriber.Progress
        /// もう 1 度聞こうとして、少しも進まずに終わった回数
        var failures: Int?
    }

    private static let queue = DispatchQueue(label: "local-transcriber", qos: .userInitiated)
    /// 声の見本の数
    private static let examples = 8
    /// 覚えている声紋が、これより似ていなければ、代わりの先生などの別の人とみなす。同じ人なら 0.7 くらい、違う人なら 0.4 くらいになる。
    private static let same: Float = 0.55

    /// weights は LocalModel.transcriber の GGUF。
    /// saved には途中まで聞いた所を書いていき、前の分があれば、その続きから聞く。
    public static func transcribe(
        _ url: URL, weights: URL, options: HaasTranscriber.Options, saved: URL? = nil, control: GenerationControl,
        progress: @escaping SpeechEngine.Progress
    ) async throws -> Heard {
        try await queue.run { try listen(url, weights: weights, options: options, saved: saved, control: control, progress: progress) }
    }

    /// parts の所を、短く区切って、もう 1 度聞く。voice を渡すと、先生の所（isFollowed）では先生の声だけを追う。
    /// 聞き直せない時は nil。
    public static func hearAgain(
        _ parts: [HaasTranscriber.Part], following voice: Voice?, in url: URL, _ heard: Heard, weights: URL, options: HaasTranscriber.Options,
        saved: URL? = nil, control: GenerationControl, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> Again? {
        try await queue.run {
            try listen(again: parts, voice, in: url, heard, weights: weights, options: options, saved: saved, control: control, progress: progress)
        }
    }

    private static func load(_ weights: URL) throws -> HaasTranscriber {
        do { return try HaasTranscriber(url: weights) } catch { throw Failure.load(error.localizedDescription) }
    }

    private static func check(_ control: GenerationControl) throws {
        try control.checkpoint()
        // iPadOS に終了させられる前に、自分で止める
        if DeviceMemory.budget?.isCritical == true { throw Failure.memory }
    }

    private static func listen(
        _ url: URL, weights: URL, options: HaasTranscriber.Options, saved: URL?, control: GenerationControl, progress: SpeechEngine.Progress
    ) throws -> Heard {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false) else {
            throw AudioError.conversion
        }
        let reader = try AudioReader(url: url, format: format), transcriber = try load(weights), length = max(reader.duration, 1)
        var latest = read(saved, of: weights)?.progress ?? HaasTranscriber.Progress()
        if latest.next > 0 { reader.skip(latest.next) }
        let sentences = try transcriber.transcribe(options, from: latest) {
            try autoreleasepool { try reader.samples() }
        } save: { new in
            latest = new
            write(Saved(model: name(weights), progress: new), to: saved)
        } checkpoint: { seconds, new in
            try check(control)
            progress(min(seconds / length, 1), pieces(new))
        }
        return Heard(pieces: pieces(sentences), progress: latest)
    }

    private static func listen(
        again parts: [HaasTranscriber.Part], _ voice: Voice?, in url: URL, _ heard: Heard, weights: URL, options: HaasTranscriber.Options,
        saved: URL?, control: GenerationControl, progress: (Double) -> Void
    ) throws -> Again? {
        let failures = read(saved, of: weights)?.failures ?? 0
        // 何度も同じ所で止まるなら、聞き直す前の文を使う
        guard failures < 3 else { return nil }
        let transcriber = try load(weights)
        write(Saved(model: name(weights), progress: heard.progress, failures: failures + 1), to: saved)
        var print: [Float]?
        if let voice, transcriber.voiceSize == FocusPrinter.size { print = try makePrint(of: voice, in: url, heard, transcriber, control) }
        let audio = try AudioWindow(url: url)
        let latest = try transcriber.hearAgain(parts, following: print, options, from: heard.progress) { range in
            try audio.samples(range)
        } save: { new in
            write(Saved(model: name(weights), progress: new), to: saved)
        } checkpoint: { ratio in
            try check(control)
            progress(ratio)
        }
        return Again(heard: Heard(pieces: pieces(transcriber.pieces(latest)), progress: latest), print: print)
    }

    /// 録音の中の見本から作った声紋に、前から覚えている声紋を合わせたもの
    private static func makePrint(
        of voice: Voice, in url: URL, _ heard: Heard, _ transcriber: HaasTranscriber, _ control: GenerationControl
    ) throws -> [Float]? {
        let printer = try FocusPrinter(url: voice.printer), audio = try AudioWindow(url: url), rate = Double(AudioWindow.sampleRate)
        let best = transcriber.clearest(voice.samples, in: heard.progress, count: examples)
        var samples: [[Float]] = []
        for span in best.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let start = Int(span.lowerBound * rate), length = min(span.upperBound - span.lowerBound, FocusPrinter.longest)
            samples.append(try audio.samples(start..<start + Int(length * rate)))
        }
        guard let new = try printer(samples.map { $0[...] }, checkpoint: { try check(control) }) else { return voice.known }
        guard let known = voice.known, VoiceGroups.similarity(new, known) >= same else { return new }
        return VoiceGroups.unit(zip(new, known).map { $0 + $1 })
    }

    // MARK: 途中まで聞いた所

    private static func name(_ weights: URL) -> String { weights.deletingLastPathComponent().lastPathComponent }

    private static func read(_ saved: URL?, of weights: URL) -> Saved? {
        guard let saved, let last = try? JSONFile.read(Saved.self, at: saved), last.model == name(weights) else { return nil }
        return last
    }

    /// 書けなくても、聞き取りは続ける
    private static func write(_ latest: Saved, to saved: URL?) {
        if let saved { try? JSONFile.write(latest, to: saved) }
    }

    private static func pieces(_ sentences: [HaasTranscriber.Piece]) -> [SpeechEngine.Piece] {
        sentences.map { SpeechEngine.Piece(text: $0.text, start: $0.start, end: $0.end, isFinal: true, full: $0.full, doubts: $0.doubts) }
    }
}
