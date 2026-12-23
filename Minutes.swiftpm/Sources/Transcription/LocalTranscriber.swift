import AVFoundation
import Foundation

/// 端末内のモデルで、録音全体を文字にする。iPadOS の文字起こしより時間はかかるが、聞き間違いが少ない。
enum LocalTranscriber {
    enum Failure: LocalizedError {
        case load(String)
        case memory

        var errorDescription: String? {
            switch self {
            case .load(let reason): "文字起こしのモデルを読み込めません。\(reason)"
            case .memory: "メモリが足りません。ほかのアプリを閉じてから、文字起こしをやり直してください。"
            }
        }
    }

    private static let queue = DispatchQueue(label: "local-transcriber", qos: .userInitiated)

    /// weights は LocalModel.transcriber の GGUF
    static func transcribe(
        _ url: URL, weights: URL, options: HaasTranscriber.Options, control: GenerationControl, progress: @escaping SpeechEngine.Progress
    ) async throws -> [SpeechEngine.Piece] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    try autoreleasepool { try listen(url, weights: weights, options: options, control: control, progress: progress) }
                })
            }
        }
    }

    private static func listen(
        _ url: URL, weights: URL, options: HaasTranscriber.Options, control: GenerationControl, progress: SpeechEngine.Progress
    ) throws -> [SpeechEngine.Piece] {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false) else {
            throw AudioError.conversion
        }
        let reader = try AudioReader(url: url, format: format)
        let transcriber: HaasTranscriber
        do { transcriber = try HaasTranscriber(url: weights) } catch { throw Failure.load(error.localizedDescription) }
        let length = max(reader.duration, 1)
        let sentences = try transcriber.transcribe(options) {
            try autoreleasepool { try samples(from: reader) }
        } checkpoint: { seconds, new in
            try control.checkpoint()
            // iPadOS に終了させられる前に、自分で止める
            if DeviceMemory.budget?.isCritical == true { throw Failure.memory }
            progress(min(seconds / length, 1), pieces(new))
        }
        return pieces(sentences)
    }

    private static func pieces(_ sentences: [HaasTranscriber.Piece]) -> [SpeechEngine.Piece] {
        sentences.map { SpeechEngine.Piece(text: $0.text, start: $0.start, end: $0.end, isFinal: true) }
    }

    private static func samples(from reader: AudioReader) throws -> [Float]? {
        guard let buffer = reader.next() else {
            if let error = reader.error { throw error }
            return nil
        }
        guard let channels = buffer.floatChannelData else { throw AudioError.conversion }
        return Array(UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
    }
}
