import AVFoundation
import MinutesEngine
import Speech

/// 授業の後に、録音全体を文字起こしする
public enum FileTranscriber {
    public static func transcribe(_ url: URL, words: [String], progress: @escaping SpeechEngine.Progress) async throws -> [SpeechEngine.Piece] {
        do {
            return try await analyze(url, words: words, progress: progress)
        } catch let reason {
            #if os(iOS)
            if !Task.isCancelled {
                do {
                    return try await SplitTranscriber.transcribe(url, words: words, progress: progress)
                } catch let denied as SplitTranscriber.Failure {
                    throw denied
                } catch {}
            }
            #endif
            throw reason
        }
    }

    private static func analyze(_ url: URL, words: [String], progress: @escaping SpeechEngine.Progress) async throws -> [SpeechEngine.Piece] {
        let engine = try await SpeechEngine.make(live: false)
        try await engine.install()
        let (analyzer, format) = try await engine.analyzer(words: words)
        let reader = try AudioReader(url: url, format: format)

        let results = Task {
            var pieces: [SpeechEngine.Piece] = []
            for try await piece in engine.pieces() where piece.isFinal {
                pieces.append(piece)
                progress(min(piece.end / max(reader.duration, 1), 1), [piece])
            }
            return pieces
        }
        do {
            let input = AsyncStream<AnalyzerInput>(unfolding: {
                Task.isCancelled ? nil : reader.next().map { AnalyzerInput(buffer: $0) }
            })
            let end = try await analyzer.analyzeSequence(input)
            try Task.checkCancellation()
            if let error = reader.error { throw error }
            if let end {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            results.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
        return try await results.value
    }
}
