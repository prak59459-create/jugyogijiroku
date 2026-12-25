import AVFoundation
import MinutesCore
import MinutesEngine

/// 文字起こしが動くかを試すための、短い声。iPad の読み上げの声で作る。
struct SpeechSample {
    var file: URL
    var seconds: Double
    /// 日本語の声がなく、音だけになった時は false
    var isSpeech: Bool

    static func make(_ text: String) async throws -> SpeechSample {
        let file = FileManager.default.temporaryDirectory.appending(path: "sample-\(UUID().uuidString).caf")
        if let seconds = try? await speak(text, to: file), seconds > 1 { return SpeechSample(file: file, seconds: seconds, isSpeech: true) }
        try? FileManager.default.removeItem(at: file)
        return SpeechSample(file: file, seconds: try hum(to: file), isSpeech: false)
    }

    /// 書いた長さ（秒）を返す
    @MainActor
    private static func speak(_ text: String, to file: URL) async throws -> Double {
        guard let voice = AVSpeechSynthesisVoice(language: "ja-JP") else { return 0 }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let synthesizer = AVSpeechSynthesizer()
        let writer = SampleWriter(file)
        return try await withCheckedThrowingContinuation { continuation in
            writer.onFinish = { continuation.resume(with: $0) }
            synthesizer.write(utterance) { buffer in writer.add(buffer) }
            // 声のデータがないと、いつまでも終わらないことがある
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                writer.finish()
                _ = synthesizer
            }
        }
    }

    /// 声の代わりの、低い音
    private static func hum(to file: URL) throws -> Double {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 80_000), let samples = buffer.floatChannelData?[0] else { return 0 }
        buffer.frameLength = 80_000
        for index in 0..<80_000 { samples[index] = Float(sin(Double(index) * 0.06) * 0.1) }
        try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer)
        return 5
    }
}

/// 読み上げの声が少しずつ届くので、ファイルに書き足していく
private final class SampleWriter: @unchecked Sendable {
    var onFinish: (Result<Double, any Error>) -> Void = { _ in }
    private let url: URL
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var seconds = 0.0
    private var isFinished = false

    init(_ url: URL) { self.url = url }

    func add(_ buffer: AVAudioBuffer) {
        guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else { return finish() }
        do {
            try lock.withLock {
                guard !isFinished else { return }
                let file = try file ?? AVAudioFile(
                    forWriting: url, settings: buffer.format.settings, commonFormat: buffer.format.commonFormat, interleaved: buffer.format.isInterleaved)
                self.file = file
                try file.write(from: buffer)
                seconds += Double(buffer.frameLength) / buffer.format.sampleRate
            }
        } catch {
            finish(error)
        }
    }

    func finish(_ error: (any Error)? = nil) {
        let isFirst = lock.withLock {
            defer { isFinished = true }
            return !isFinished
        }
        guard isFirst else { return }
        // 閉じるまで、最後の部分が書かれない
        lock.withLock { file = nil }
        onFinish(error.map { .failure($0) } ?? .success(seconds))
    }
}
