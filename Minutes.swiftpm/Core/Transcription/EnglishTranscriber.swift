#if os(iOS)
import AVFoundation
import MinutesEngine
import Speech

/// 英語の授業で、カタカナで書かれた英語の文を、英語の音声認識で聞き直す。端末の中だけでできる時は、音声を外に送らない。
public enum EnglishTranscriber {
    public static func rewrite(_ utterances: [Utterance], audio url: URL) async -> [Utterance] {
        let indices = EnglishSpans.candidates(in: utterances)
        guard !indices.isEmpty, SFSpeechRecognizer.authorizationStatus() == .authorized,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable,
              let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1) else { return utterances }
        var result = utterances, count = 0
        for index in indices {
            if Task.isCancelled { break }
            let utterance = utterances[index]
            guard let buffer = try? clip(url, from: utterance.start - 0.2, to: utterance.end + 0.3, format: format),
                  let english = try? await recognize(buffer, with: recognizer), EnglishSpans.accepts(english, for: utterance.text) else { continue }
            if result[index].original == nil { result[index].original = utterance.text }
            result[index].text = english
            result[index].full = nil
            result[index].doubts = nil
            count += 1
        }
        if count > 0 { Journal.write("英語で聞き直した: \(count)行") }
        return result
    }

    /// start 秒から end 秒までの音
    private static func clip(_ url: URL, from start: Double, to end: Double, format: AVAudioFormat) throws -> AVAudioPCMBuffer? {
        let reader = try AudioReader(url: url, format: format), first = max(start, 0)
        reader.skip(Int(first * format.sampleRate))
        let count = Int((end - first) * format.sampleRate)
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let target = buffer.floatChannelData?[0] else { return nil }
        while Int(buffer.frameLength) < count, let next = reader.next(), let source = next.floatChannelData?[0] {
            let take = min(Int(next.frameLength), count - Int(buffer.frameLength))
            (target + Int(buffer.frameLength)).update(from: source, count: take)
            buffer.frameLength += AVAudioFrameCount(take)
        }
        return buffer.frameLength > 0 ? buffer : nil
    }

    private static func recognize(_ buffer: AVAudioPCMBuffer, with recognizer: SFSpeechRecognizer) async throws -> String {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.append(buffer)
        request.endAudio()
        let once = Once()
        return try await withCheckedThrowingContinuation { continuation in
            _ = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let text = result.bestTranscription.formattedString
                    once.run { continuation.resume(returning: text) }
                } else if let error {
                    once.run { continuation.resume(throwing: error) }
                }
            }
        }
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
