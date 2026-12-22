import Foundation
import Testing
@testable import MinutesCore

@Suite struct OpenAIWriterTests {
    @Test func readsAnswer() throws {
        let answer = ##"{"output":[{"type":"reasoning"},{"type":"message","content":[{"type":"output_text","text":"# 光"},{"type":"output_text","text":"の性質"}]}]}"##
        #expect(try OpenAIWriter.text(from: Data(answer.utf8)) == "# 光の性質")
        let cut = #"{"output":[],"incomplete_details":{"reason":"max_output_tokens"}}"#
        #expect(throws: OpenAIWriter.Failure.self) { try OpenAIWriter.text(from: Data(cut.utf8)) }
    }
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
}

@Suite struct LocalModelTests {
    @Test func detectsBrokenDownload() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "model")
        try Data("abc".utf8).write(to: file)
        var model = LocalModel.standard
        #expect(throws: LocalModel.Failure.broken) { try model.verify(file) }
        model.sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        try model.verify(file)
    }
}

/// 標準のモデルで実際に議事録を作る。MINUTES_GGUF にモデルの場所がある時だけ行う。
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["MINUTES_GGUF"] != nil))
struct LlamaTests {
    private var model: URL { URL(filePath: ProcessInfo.processInfo.environment["MINUTES_GGUF"] ?? "") }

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
        try LocalModel.standard.verify(model)
        var options = LlamaRunner.Options()
        options.thinkingTokens = 300
        options.isFinished = { MinutesText.isStartingOver($0) }
        let (lesson, transcript) = lesson
        let headings = SubjectTemplate.headings(for: "理科", in: SubjectTemplate.standard)
        let prompt = PromptBuilder.build(lesson: lesson, transcript: transcript, headings: headings, words: ["反射", "乱反射"], nextLesson: day("2027-04-15"))
        let output = try await LlamaRunner.generate(model: model, prompt: prompt, options: options, control: GenerationControl()) { _ in }
        print(output)
        let result = try MinutesText.parse(output, headings: headings, subject: "理科")
        #expect(MinutesText.sections(of: result.body).map(\.heading).starts(with: ["要点", "授業の流れ"]))
        #expect(result.body.contains("反射の法則"))
        let passages = PromptBuilder.passages(lesson: lesson, transcript: transcript, nextLesson: day("2027-04-15"))
        let body = ScheduleCheck.correct(result.body, passages: passages, on: lesson.date)
        #expect(HomeworkExtractor.items(in: body).contains { $0.due == day("2027-04-19") })
    }

    @Test(.timeLimit(.minutes(2))) func stopsWhenCancelled() async throws {
        let control = GenerationControl()
        let short = Prompt(system: "", user: "光の性質を説明してください。")
        await #expect(throws: CancellationError.self) {
            _ = try await LlamaRunner.generate(model: model, prompt: short, options: .init(), control: control) { progress in
                if case .thinking = progress { control.cancel() }
            }
        }
    }

    @Test func explainsBrokenModel() async throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "broken.gguf")
        try Data("GGUF".utf8).write(to: file)
        await #expect(throws: LlamaRunner.Failure.self) {
            _ = try await LlamaRunner.generate(model: file, prompt: Prompt(system: "", user: ""), options: .init(), control: GenerationControl()) { _ in }
        }
    }
}

/// 日本語の音声ファイルを文字にする。MINUTES_SPEECH に音声の場所がある時だけ行う。
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MINUTES_SPEECH"] != nil))
struct SpeechTests {
    @Test(.timeLimit(.minutes(10))) func transcribesFile() async throws {
        let url = URL(filePath: ProcessInfo.processInfo.environment["MINUTES_SPEECH"] ?? "")
        let pieces = try await FileTranscriber.transcribe(url, words: ["乱反射"]) { _ in }
        for piece in pieces { print(piece) }
        #expect(pieces.map(\.text).joined().contains("反射"))
        #expect(pieces.allSatisfy { $0.isFinal && $0.start <= $0.end })
        #expect(zip(pieces, pieces.dropFirst()).allSatisfy { $0.start <= $1.start })
    }
}
