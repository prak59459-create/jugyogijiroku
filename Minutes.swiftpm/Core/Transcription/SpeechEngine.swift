import AVFoundation
import CoreMedia
import MinutesEngine
import Speech

/// iPadOS の端末内文字起こし。新しい SpeechTranscriber が使えない機種では DictationTranscriber を使う。
public struct SpeechEngine: Sendable {
    public struct Piece: Sendable, Equatable {
        public var text: String
        /// 音声の先頭からの秒数
        public var start: Double
        public var end: Double
        public var isFinal: Bool
        /// 「えー」なども省かずに書いた文。text と同じ時は nil。
        public var full: String?
        /// 聞き取りに自信がない言葉
        public var doubts: [String] = []

        public init(text: String, start: Double, end: Double, isFinal: Bool, full: String? = nil, doubts: [String] = []) {
            self.text = text
            self.start = start
            self.end = end
            self.isFinal = isFinal
            self.full = full
            self.doubts = doubts
        }
    }

    /// 録音全体を文字にする間の様子。終わった割合と、新しくできた文を渡す。最初からやり直す時は、割合を 0 にする。
    public typealias Progress = @Sendable (Double, [Piece]) -> Void

    public enum Failure: Guided {
        case unsupported
        case notInstalled

        public var errorDescription: String? {
            switch self {
            case .unsupported: "この iPad では日本語の文字起こしが使えません。"
            case .notInstalled: "文字起こしのデータがまだ入っていません。インターネットにつないでください。"
            }
        }

        public var step: NextStep? {
            switch self {
            case .unsupported: .models
            case .notInstalled: .again
            }
        }
    }

    private enum Module: Sendable {
        case speech(SpeechTranscriber)
        case dictation(DictationTranscriber)
    }

    private let module: Module

    public static func make(live: Bool) async throws -> SpeechEngine {
        let japanese = Locale(identifier: "ja-JP")
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: japanese) {
            return SpeechEngine(module: .speech(SpeechTranscriber(
                locale: locale, transcriptionOptions: [],
                reportingOptions: live ? [.volatileResults, .fastResults] : [], attributeOptions: [.audioTimeRange])))
        }
        if let locale = await DictationTranscriber.supportedLocale(equivalentTo: japanese) {
            // 机の横に置いた端末で、離れた先生の声を拾う
            return SpeechEngine(module: .dictation(DictationTranscriber(
                locale: locale, contentHints: [.farField], transcriptionOptions: [.punctuation],
                reportingOptions: live ? [.volatileResults] : [], attributeOptions: [.audioTimeRange])))
        }
        throw Failure.unsupported
    }

    public var name: String {
        switch module {
        case .speech: "SpeechTranscriber"
        case .dictation: "DictationTranscriber"
        }
    }

    private var modules: [any SpeechModule] {
        switch module {
        case .speech(let transcriber): [transcriber]
        case .dictation(let transcriber): [transcriber]
        }
    }

    var isInstalled: Bool {
        get async { await AssetInventory.status(forModules: modules) == .installed }
    }

    /// 日本語のデータがなければダウンロードする
    public func install() async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await request.downloadAndInstall()
        }
    }

    /// words は聞き取りの手がかりにする専門用語
    func analyzer(words: [String]) async throws -> (analyzer: SpeechAnalyzer, format: AVAudioFormat) {
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules) else { throw Failure.notInstalled }
        let analyzer = SpeechAnalyzer(modules: modules)
        if !words.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = words
            try await analyzer.setContext(context)
        }
        return (analyzer, format)
    }

    public func pieces() -> AsyncThrowingStream<Piece, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    switch module {
                    case .speech(let transcriber):
                        for try await result in transcriber.results {
                            SpeechEngine.split(result.text, range: result.range, isFinal: result.isFinal).forEach { continuation.yield($0) }
                        }
                    case .dictation(let transcriber):
                        for try await result in transcriber.results {
                            SpeechEngine.split(result.text, range: result.range, isFinal: result.isFinal).forEach { continuation.yield($0) }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// 確定した結果は文ごとに分け、再生位置を細かく選べるようにする
    private static func split(_ text: AttributedString, range: CMTimeRange, isFinal: Bool) -> [Piece] {
        let whole = Piece(text: String(text.characters), start: seconds(range.start), end: seconds(range.end), isFinal: isFinal)
        guard isFinal else { return [whole] }
        var pieces: [Piece] = []
        var current: Piece?
        for run in text.runs {
            let part = String(text[run.range].characters)
            let time = run.audioTimeRange
            let end = time.map { seconds($0.end) } ?? current?.end ?? whole.start
            if current == nil {
                current = Piece(text: "", start: time.map { seconds($0.start) } ?? pieces.last?.end ?? whole.start, end: end, isFinal: true)
            }
            current?.text += part
            current?.end = end
            if let last = part.last, "。？！?!".contains(last), let done = current {
                pieces.append(done)
                current = nil
            }
        }
        if let current { pieces.append(current) }
        return pieces.compactMap { piece in
            var piece = piece
            piece.text = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return piece.text.isEmpty ? nil : piece
        }
    }

    private static func seconds(_ time: CMTime) -> Double {
        time.isNumeric ? time.seconds : 0
    }
}
