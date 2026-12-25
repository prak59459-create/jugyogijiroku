#if os(iOS)
import AVFoundation
import MinutesEngine
import Speech

/// 新しい仕組み (SpeechEngine) が動かない時の文字起こし。
/// 土台の LocalLLM が Swift Playground で使っている SFSpeechRecognizer に、録音を 1 分弱ずつ渡す。
public enum SplitTranscriber {
    public enum Failure: Guided {
        case denied

        public var errorDescription: String? { "音声認識が許可されていません。設定アプリの Playgrounds で「音声認識」をオンにしてください。" }
        public var step: NextStep? { .permission }
    }

    public static func transcribe(_ url: URL, words: [String], progress: @escaping SpeechEngine.Progress) async throws -> [SpeechEngine.Piece] {
        guard await authorization() == .authorized else { throw Failure.denied }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP")), recognizer.isAvailable,
              let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1) else { throw SpeechEngine.Failure.unsupported }
        let reader = try AudioReader(url: url, format: format)
        var pieces: [SpeechEngine.Piece] = []
        var failure: (any Error)?
        var waiting: [AVAudioPCMBuffer] = []
        var start = 0.0
        progress(0, [])
        while true {
            try Task.checkCancellation()
            while seconds(of: waiting[...]) < 55, let buffer = reader.next() { waiting.append(buffer) }
            if let error = reader.error { throw error }
            if waiting.isEmpty { break }
            let part = waiting.prefix(quietPlace(in: waiting))
            var new: [SpeechEngine.Piece] = []
            do {
                new = try await recognize(part, words: words, with: recognizer, from: start)
            } catch {
                // 誰も話していない所も失敗になる
                failure = error
            }
            pieces += new
            start += seconds(of: part)
            waiting.removeFirst(part.count)
            progress(min(start / max(reader.duration, 1), 1), new)
        }
        if pieces.isEmpty, let failure { throw failure }
        return pieces
    }

    /// 録音や取り込みを始めた時に呼び、初めての時だけ許可を聞く。
    /// 文字起こしの途中で聞くと、その時の操作の邪魔になり、誰も見ていなければ止まったままになる。
    public static func askPermission() { SFSpeechRecognizer.requestAuthorization { _ in } }

    private static func authorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    private static func seconds(of buffers: ArraySlice<AVAudioPCMBuffer>) -> Double {
        buffers.reduce(0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
    }

    /// 言葉の途中で切らないよう、40 秒より後でいちばん静かな所を選ぶ
    private static func quietPlace(in buffers: [AVAudioPCMBuffer]) -> Int {
        var end = 0.0
        var best = (count: buffers.count, loudness: Float.infinity)
        for (index, buffer) in buffers.enumerated() {
            end += Double(buffer.frameLength) / buffer.format.sampleRate
            guard end > 40, let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { continue }
            var sum: Float = 0
            for frame in 0..<Int(buffer.frameLength) { sum += abs(samples[frame]) }
            let loudness = sum / Float(buffer.frameLength)
            if loudness < best.loudness { best = (index + 1, loudness) }
        }
        return best.count
    }

    private static func recognize(
        _ buffers: ArraySlice<AVAudioPCMBuffer>, words: [String], with recognizer: SFSpeechRecognizer, from start: Double
    ) async throws -> [SpeechEngine.Piece] {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        request.contextualStrings = Array(words.prefix(100))
        // 端末の中だけでできる時は、音声を外に送らない
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        for buffer in buffers { request.append(buffer) }
        request.endAudio()
        let once = Once()
        return try await withCheckedThrowingContinuation { continuation in
            _ = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let pieces = split(result.bestTranscription, from: start)
                    once.run { continuation.resume(returning: pieces) }
                } else if let error {
                    once.run { continuation.resume(throwing: error) }
                }
            }
        }
    }

    /// 句点ごとに分ける
    private static func split(_ transcription: SFTranscription, from start: Double) -> [SpeechEngine.Piece] {
        let text = transcription.formattedString as NSString
        let segments = transcription.segments
        var pieces: [SpeechEngine.Piece] = []
        var current: SpeechEngine.Piece?
        for (index, segment) in segments.enumerated() {
            let from = segment.substringRange.location
            let to = index + 1 < segments.count ? segments[index + 1].substringRange.location : text.length
            guard from >= 0, from < to, to <= text.length else { continue }
            let part = text.substring(with: NSRange(location: from, length: to - from))
            let begins = start + segment.timestamp, ends = begins + segment.duration
            var piece = current ?? SpeechEngine.Piece(text: "", start: begins, end: ends, isFinal: true)
            piece.text += part
            piece.end = ends
            if let last = part.last, "。？！?!".contains(last) {
                pieces.append(piece)
                current = nil
            } else {
                current = piece
            }
        }
        if let current { pieces.append(current) }
        return pieces
    }

    /// 結果と失敗の両方が届いても、1 回だけ受け取る
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var isDone = false

        func run(_ action: () -> Void) {
            let isFirst = lock.withLock {
                defer { isDone = true }
                return !isDone
            }
            if isFirst { action() }
        }
    }
}
#endif
