import AVFoundation
import CoreMedia
import MinutesEngine
import Speech

/// 録音中の文字起こし。ここで失敗しても録音は続く。
@MainActor
public final class LiveTranscriber {
    public init() {}

    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var converter: BufferConverter?
    private var results: Task<Void, Never>?

    public func start(
        words: [String], onPiece: @escaping (SpeechEngine.Piece) -> Void, onFailure: @escaping (Error) -> Void
    ) async throws {
        let engine = try await SpeechEngine.make(live: true)
        guard await engine.isInstalled else {
            Task.detached { try? await engine.install() }
            throw SpeechEngine.Failure.notInstalled
        }
        let (analyzer, format) = try await engine.analyzer(words: words)
        converter = try BufferConverter(from: RecordingFile.format, to: format)
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        results = Task {
            do {
                for try await piece in engine.pieces() { onPiece(piece) }
            } catch {
                if !Task.isCancelled { onFailure(error) }
            }
        }
        try await analyzer.start(inputSequence: stream)
        self.analyzer = analyzer
        input = continuation
    }

    /// start は録音の先頭からのフレーム数。文字の時刻を録音に合わせるために渡す。
    public func feed(_ buffer: AVAudioPCMBuffer, start: Int64) {
        guard let input, let converted = try? converter?.convert(buffer), converted.frameLength > 0 else { return }
        let time = CMTime(value: start, timescale: CMTimeScale(RecordingFile.format.sampleRate))
        input.yield(AnalyzerInput(buffer: converted, bufferStartTime: time))
    }

    /// 授業の後に全体を文字起こしし直すので、残りの結果は待たない
    public func stop() {
        results?.cancel()
        results = nil
        input?.finish()
        input = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }
}
