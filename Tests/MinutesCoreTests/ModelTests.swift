import AVFoundation
import Foundation
import Testing
@testable import MinutesCore

/// 決めた返事を順に返す、にせの OpenAI
private final class FakeOpenAI: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var answers: [(status: Int, body: String)] = []
    nonisolated(unsafe) static var requests: [[String: Any]] = []

    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeOpenAI.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = Data(), part = [UInt8](repeating: 0, count: 4096)
        if let stream = request.httpBodyStream {
            stream.open()
            while case let count = stream.read(&part, maxLength: part.count), count > 0 { body += part[..<count] }
        }
        FakeOpenAI.requests.append((try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:])
        let answer = FakeOpenAI.answers.removeFirst()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        // 行や文字の途中で分かれて届くことがある
        let data = Data(answer.body.utf8)
        for start in stride(from: 0, to: data.count, by: 7) { client?.urlProtocol(self, didLoad: data[start..<min(start + 7, data.count)]) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite(.serialized) struct OpenAIWriterTests {
    private func events(_ events: String...) -> String {
        events.map { "event: x\r\ndata: \($0)\r\n\r\n" }.joined()
    }

    private func write(_ answers: (Int, String)...) async throws -> (text: String, progress: [GenerationProgress]) {
        FakeOpenAI.answers = answers.map { (status: $0.0, body: $0.1) }
        FakeOpenAI.requests = []
        let log = Log<GenerationProgress>()
        let text = try await OpenAIWriter.generate(prompt: Prompt(system: "決まり", user: "授業"), model: "m", key: "k", session: FakeOpenAI.session) { log.add($0) }
        return (text, log.values)
    }

    private func failure(_ answers: (Int, String)...) async -> OpenAIWriter.Failure? {
        FakeOpenAI.answers = answers.map { (status: $0.0, body: $0.1) }
        do {
            _ = try await OpenAIWriter.generate(prompt: Prompt(system: "", user: ""), model: "m", key: "k", session: FakeOpenAI.session) { _ in }
            return nil
        } catch {
            return error as? OpenAIWriter.Failure
        }
    }

    /// 考えたことと書きかけの文章が、できあがる前に届く
    @Test func showsTextAsItArrives() async throws {
        let result = try await write((200, events(
            #"{"type":"response.created","response":{"output":[],"incomplete_details":null,"error":null}}"#,
            #"{"type":"response.reasoning_summary_part.added","part":{"type":"summary_text","text":""}}"#,
            #"{"type":"response.reasoning_summary_text.delta","delta":"宿題を"}"#,
            #"{"type":"response.reasoning_summary_text.done","text":"宿題を"}"#,
            #"{"type":"response.reasoning_summary_part.added","part":{"type":"summary_text","text":""}}"#,
            #"{"type":"response.reasoning_summary_text.delta","delta":"探す"}"#,
            #"{"type":"response.output_item.added","item":{"type":"message","content":[]}}"#,
            ###"{"type":"response.output_text.delta","delta":"## 要点\n"}"###,
            #"{"type":"response.output_text.delta","delta":"- 光"}"#,
            #"{"type":"response.output_text.done"}"#,
            #"{"type":"response.completed","response":{"output":[],"incomplete_details":null,"error":null}}"#)))
        #expect(result.text == "## 要点\n- 光")
        #expect(result.progress.contains(.thinking("宿題を", nil)) && result.progress.contains(.thinking("宿題を\n\n探す", nil)))
        #expect(result.progress.last == .writing("## 要点\n- 光"))
        let request = try #require(FakeOpenAI.requests.first)
        #expect(request["stream"] as? Bool == true && request["store"] as? Bool == false && request["input"] as? String == "授業")
        #expect((request["reasoning"] as? [String: Any])?["summary"] as? String == "auto")
    }

    /// 本人確認をしていないと断られるものは、頼まずにやり直す
    @Test func asksAgainWithoutRefusedParts() async throws {
        func refusal(_ part: String) -> (Int, String) { (400, #"{"error":{"message":"must be verified","param":"\#(part)"}}"#) }
        let whole = ##"{"output":[{"type":"message","content":[{"type":"output_text","text":"# 光"}]}]}"##
        let result = try await write(refusal("reasoning.summary"), refusal("stream"), (200, whole))
        #expect(result.text == "# 光" && FakeOpenAI.requests.count == 3)
        #expect((FakeOpenAI.requests[1]["reasoning"] as? [String: Any])?["summary"] == nil && FakeOpenAI.requests[1]["stream"] as? Bool == true)
        #expect(FakeOpenAI.requests[2]["stream"] as? Bool == false)
        #expect(await failure(refusal("model")) == .server(400, "must be verified"))
    }

    @Test func explainsFailures() async {
        #expect(await failure((401, "{}")) == .key)
        #expect(await failure((429, "{}")) == .quota)
        #expect(await failure((200, events(#"{"type":"error","message":"混んでいます"}"#))) == .stopped("混んでいます"))
        #expect(await failure((200, events(#"{"type":"response.failed","response":{"output":[],"error":{"code":"server_error","message":"失敗"}}}"#))) == .stopped("失敗"))
        #expect(await failure((200, events(#"{"type":"response.incomplete","response":{"output":[],"incomplete_details":{"reason":"max_output_tokens"}}}"#)))
            == .unfinished("max_output_tokens"))
        // 終わりの知らせが来ないまま切れた
        #expect(await failure((200, events(#"{"type":"response.output_text.delta","delta":"光"}"#))) == .unfinished("接続が切れました"))
    }

    @Test func readsAnswer() throws {
        let answer = ##"{"output":[{"type":"reasoning"},{"type":"message","content":[{"type":"output_text","text":"# 光"},{"type":"output_text","text":"の性質"}]}]}"##
        #expect(try OpenAIWriter.text(from: Data(answer.utf8)) == "# 光の性質")
        let cut = #"{"output":[],"incomplete_details":{"reason":"max_output_tokens"}}"#
        #expect(throws: OpenAIWriter.Failure.self) { try OpenAIWriter.text(from: Data(cut.utf8)) }
    }
}

/// 別のスレッドから届くものをためておく
private final class Log<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Value] = []

    var values: [Value] { lock.withLock { stored } }
    func add(_ value: Value) { lock.withLock { stored.append(value) } }
}

@Suite struct GenerationControlTests {
    @Test func waitsAndCancels() async throws {
        let control = GenerationControl()
        try control.checkpoint()
        control.setPaused(true)
        let waiting = Task.detached { try control.checkpoint() }
        try await Task.sleep(for: .milliseconds(200))
        control.cancel()
        await #expect(throws: CancellationError.self) { try await waiting.value }
    }

    /// 裏へ回ったかどうかは、止まった回数で分かる
    @Test func countsPauses() {
        let control = GenerationControl()
        control.setPaused(true)
        control.setPaused(true)
        control.setPaused(false)
        #expect(control.pauses == 1)
        control.setPaused(true)
        #expect(control.pauses == 2)
    }
}

@Suite struct LocalModelTests {
    @Test func detectsBrokenDownload() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "model")
        try Data("abc".utf8).write(to: file)
        var model = LocalModel.writer
        #expect(throws: LocalModel.Failure.broken) { try model.verify(file) }
        model.sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        try model.verify(file)
    }

    @Test func explainsBrokenModel() async throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "broken.gguf")
        try Data("GGUF".utf8).write(to: file)
        #expect(throws: (any Error).self) { try LocalModel.writer.prepare(file, in: folder.url.appending(path: "model")) { _ in } }
        #expect(!LocalModel.writer.isReady(in: folder.url.appending(path: "model")))
        await #expect(throws: LocalWriter.Failure.self) {
            _ = try await LocalWriter.generate(model: folder.url, prompt: Prompt(system: "", user: ""), options: .init(), control: GenerationControl()) { _ in }
        }

        let audio = folder.url.appending(path: "a.caf"), recording = try RecordingFile(url: audio)
        try recording.append(tone(seconds: 1, format: RecordingFile.format))
        try recording.finish()
        await #expect(throws: LocalTranscriber.Failure.self) {
            _ = try await LocalTranscriber.transcribe(audio, weights: file, options: .init(), control: GenerationControl()) { _, _ in }
        }
    }

    /// 文字起こしのモデルは変えずに、そのまま置く
    @Test func placesModel() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "a.gguf"), place = folder.url.appending(path: "model")
        try Data("GGUF".utf8).write(to: file)
        #expect(!LocalModel.transcriber.isReady(in: place))
        try LocalModel.transcriber.prepare(file, in: place) { _ in }
        #expect(LocalModel.transcriber.isReady(in: place) && !FileManager.default.fileExists(atPath: file.path))
        #expect(try Data(contentsOf: LocalModel.transcriber.weights(in: place)) == Data("GGUF".utf8))
    }
}

/// 標準のモデルで実際に議事録を作る。MINUTES_GGUF にモデルの場所がある時だけ行う。
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["MINUTES_GGUF"] != nil))
struct LocalWriterTests {
    /// 変換は 1 回だけ行う
    private static let folder = Result {
        let folder = try TemporaryFolder()
        let source = URL(filePath: ProcessInfo.processInfo.environment["MINUTES_GGUF"] ?? "")
        try LocalModel.writer.verify(source)
        try LocalModel.writer.prepare(source, in: folder.url) { _ in }
        return folder
    }

    private let model: URL

    init() throws { model = try LocalWriterTests.folder.get().url }

    private var lesson: (lesson: Lesson, transcript: Transcript) {
        let lesson = Lesson(date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date(), marks: [165])
        let lines: [(Double, Speaker, String)] = [
            (0, .teacher, "はい、始めます。今日は教科書の142ページ、光の性質に入ります。"),
            (160, .teacher, "光はまっすぐ進みます。これを光の直進と言います。テストに出すので線を引いてください。"),
            (435, .teacher, "入射角が30度のとき反射角も30度。入射角と反射角は等しい。これを反射の法則と言います。"),
            (560, .student, "先生、でこぼこした物でも同じ角度で反射するんですか。"),
            (568, .teacher, "一つ一つの光は反射の法則どおりです。面の向きがばらばらなので、いろんな方向に反射する。これを乱反射と言います。"),
            (2610, .teacher, "宿題です。ワークの24ページから26ページ、来週の月曜日に集めます。"),
            (2820, .teacher, "次回は凸レンズをやります。定規を持ってきてください。"),
        ]
        return (lesson, Transcript(utterances: lines.map { Utterance(start: $0.0, end: $0.0 + 20, speaker: $0.1, text: $0.2) }, complete: true))
    }

    /// GPU がない Mac では 10 分を超えることがある
    @Test(.timeLimit(.minutes(20))) func writesMinutes() async throws {
        var options = LocalWriter.Options()
        options.thinkingTokens = 300
        options.isFinished = { MinutesText.isStartingOver($0) }
        let (lesson, transcript) = lesson
        let headings = SubjectTemplate.headings(for: "理科", in: SubjectTemplate.standard)
        let prompt = PromptBuilder.build(lesson: lesson, transcript: transcript, headings: headings, words: ["反射", "乱反射"], nextLesson: day("2027-04-15"))
        let start = Date(), log = Log<GenerationProgress>()
        let output = try await LocalWriter.generate(model: model, prompt: prompt, options: options, control: GenerationControl()) { log.add($0) }
        print(output)
        print("議事録: \(Int(Date().timeIntervalSince(start)))秒")
        let result = try MinutesText.parse(output, headings: headings, subject: "理科")
        #expect(MinutesText.sections(of: result.body).map(\.heading).starts(with: ["要点", "授業の流れ"]))
        #expect(result.body.contains("反射の法則"))
        let passages = PromptBuilder.passages(lesson: lesson, transcript: transcript, nextLesson: day("2027-04-15"))
        let body = ScheduleCheck.correct(result.body, passages: passages, on: lesson.date)
        #expect(HomeworkExtractor.items(in: body).contains { $0.due == day("2027-04-19") })

        // 考えていることと書いている文章が、少しずつ長くなりながら届く
        let thoughts = log.values.compactMap { progress -> String? in if case .thinking(let text, _) = progress { text } else { nil } }
        let drafts = log.values.compactMap { progress -> String? in if case .writing(let text) = progress { text } else { nil } }
        print("考えたこと:", thoughts.last ?? "")
        #expect(thoughts.first == prompt.thinking && thoughts.count > 5 && zip(thoughts, thoughts.dropFirst()).allSatisfy { $1.hasPrefix($0) })
        #expect(drafts.count > 5 && zip(drafts, drafts.dropFirst()).allSatisfy { $1.hasPrefix($0) } && output.hasPrefix(drafts.last ?? "?"))
    }

    @Test(.timeLimit(.minutes(5))) func stopsWhenCancelled() async throws {
        let control = GenerationControl()
        let short = Prompt(system: "", user: "光の性質を説明してください。")
        await #expect(throws: CancellationError.self) {
            _ = try await LocalWriter.generate(model: model, prompt: short, options: .init(), control: control) { progress in
                if case .thinking = progress { control.cancel() }
            }
        }
    }
}

/// 文字起こしのモデルで、録音のファイルを文字にする。HAAS_GGUF にモデルの場所がある時だけ行う。
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["HAAS_GGUF"] != nil))
struct HaasFileTests {
    private let folder: TemporaryFolder
    private let weights = URL(filePath: ProcessInfo.processInfo.environment["HAAS_GGUF"] ?? "")

    init() throws {
        folder = try TemporaryFolder()
        try LocalModel.transcriber.verify(weights)
    }

    /// 2 つの文を、format の音声として 1 秒の間をあけて書き出す
    private func read(as format: AVAudioFormat, _ write: (AVAudioPCMBuffer) throws -> Void) throws {
        for number in 1...2 {
            let source = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures/speech-\(number).wav")
            let reader = try AudioReader(url: source, format: format)
            while let buffer = reader.next() { if buffer.frameLength > 0 { try write(buffer) } }
            if let error = reader.error { throw error }
            let silence = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate)))
            silence.frameLength = silence.frameCapacity
            try write(silence)
        }
    }

    private func check(_ audio: URL) async throws {
        var options = HaasTranscriber.Options()
        options.words = Glossary(entries: [GlossaryEntry(word: "CEP", misheard: ["シーイーピー"])]).hints(for: "理科")
        let log = Log<Double>()
        let pieces = try await LocalTranscriber.transcribe(audio, weights: weights, options: options, control: GenerationControl()) { ratio, _ in log.add(ratio) }
        print(audio.lastPathComponent, pieces)
        #expect(pieces.map { KanjiNumber.arabic(in: $0.text) } == [
            "マルテリーにとっては、4年間で5度目のCEPです。", "今シーズン最初の発病例が報告されたのは7月下旬でした。",
        ])
        for (piece, start) in zip(pieces, [2.24, 10.8]) { #expect(abs(piece.start - start) < 0.3) }
        let ratios = log.values
        #expect(ratios.last ?? 0 > 0.99 && ratios == ratios.sorted())
    }

    /// アプリで録って圧縮したもの
    @Test(.timeLimit(.minutes(20))) func hearsOwnRecording() async throws {
        let recording = try RecordingFile(url: folder.url.appending(path: "a.caf")), audio = folder.url.appending(path: "a.m4a")
        try read(as: RecordingFile.format) { try recording.append($0) }
        try recording.finish()
        try AudioEncoder.encode(folder.url.appending(path: "a.caf"), to: audio)
        try await check(audio)
    }

    /// ほかのアプリで、ちがう形式で録ったもの
    @Test(.timeLimit(.minutes(20))) func hearsOtherRecording() async throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)), audio = folder.url.appending(path: "b.m4a")
        let file = try AVAudioFile(forWriting: audio, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2])
        try read(as: format) { try file.write(from: $0) }
        file.close()
        try await check(audio)
    }

    @Test(.timeLimit(.minutes(20))) func stopsWhenCancelled() async throws {
        let recording = try RecordingFile(url: folder.url.appending(path: "a.caf"))
        try read(as: RecordingFile.format) { try recording.append($0) }
        try recording.finish()
        let control = GenerationControl(), audio = folder.url.appending(path: "a.caf")
        await #expect(throws: CancellationError.self) {
            _ = try await LocalTranscriber.transcribe(audio, weights: weights, options: .init(), control: control) { _, _ in control.cancel() }
        }
    }
}

/// 日本語の音声ファイルを文字にする。MINUTES_SPEECH に音声の場所がある時だけ行う。
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MINUTES_SPEECH"] != nil))
struct SpeechTests {
    @Test(.timeLimit(.minutes(10))) func transcribesFile() async throws {
        let url = URL(filePath: ProcessInfo.processInfo.environment["MINUTES_SPEECH"] ?? "")
        let log = Log<[SpeechEngine.Piece]>()
        let pieces = try await FileTranscriber.transcribe(url, words: ["乱反射"]) { log.add($1) }
        for piece in pieces { print(piece) }
        #expect(log.values.flatMap { $0 } == pieces)
        #expect(pieces.map(\.text).joined().contains("反射"))
        #expect(pieces.allSatisfy { $0.isFinal && $0.start <= $0.end })
        #expect(zip(pieces, pieces.dropFirst()).allSatisfy { $0.start <= $1.start })
    }
}
