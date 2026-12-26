import AVFoundation
import Foundation
import Testing
@testable import MinutesCore
@testable import MinutesEngine

@Suite struct GenerationControlTests {
    @Test func waitsAndCancels() async throws {
        let control = GenerationControl()
        try control.checkpoint()
        control.setPaused(true)
        let waiting = Task { try await DispatchQueue.global().run { try control.checkpoint() } }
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
        var model = LocalModel.lfm3
        #expect(throws: LocalModel.Failure.broken) { try model.verify(file) }
        model.sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        try model.verify(file)
    }

    @Test func explainsBrokenModel() async throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "broken.gguf")
        try Data("GGUF".utf8).write(to: file)
        for model in WriterModel.allCases.map(\.model) {
            #expect(throws: (any Error).self) { try model.prepare(file, in: folder.url.appending(path: "model")) { _ in } }
            #expect(!model.isReady(in: folder.url.appending(path: "model")))
            await #expect(throws: LocalWriter.Failure.self) {
                _ = try await LocalWriter.generate(
                    model: model, in: folder.url, prompt: Prompt(system: "", user: ""), options: .init(for: .lfm3), control: GenerationControl()) { _ in }
            }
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

    /// 9B のモデルは、重みを変えずに、単語の表だけを取り出して置く。同じ形の小さなモデルで、最後まで書けることを確かめる。
    @Test func writesWithoutConversion() async throws {
        let folder = try TemporaryFolder(), file = folder.url.appending(path: "a.gguf"), place = folder.url.appending(path: "model")
        let tiny = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures/tiny-bonsai.gguf")
        try FileManager.default.copyItem(at: tiny, to: file)
        try LocalModel.bonsai.prepare(file, in: place) { _ in }
        #expect(LocalModel.bonsai.isReady(in: place) && FileManager.default.contentsEqual(atPath: LocalModel.bonsai.weights(in: place).path, andPath: tiny.path))
        var options = LocalWriter.Options(for: .bonsai)
        options.answerTokens = 60
        let log = Log<GenerationProgress>()
        do {
            _ = try await LocalWriter.generate(
                model: .bonsai, in: place, prompt: Prompt(system: "abc", user: "光"), options: options, control: GenerationControl()) { log.add($0) }
        } catch LocalWriter.Failure.unfinished {
            // 重みが乱数なので、書き終わらないことがある
        }
        #expect(log.values.contains(.loading) && log.values.contains { if case .writing = $0 { true } else { false } })
        withExtendedLifetime(folder) {}
    }

    /// 途中で止まっても、次は書いた所から続ける。頼む文章が違えば、最初から書く。
    @Test func continuesWriting() async throws {
        let folder = try TemporaryFolder(), file = folder.url.appending(path: "a.gguf"), place = folder.url.appending(path: "model")
        let tiny = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures/tiny-bonsai.gguf")
        try FileManager.default.copyItem(at: tiny, to: file)
        try LocalModel.bonsai.prepare(file, in: place) { _ in }
        let saved = folder.url.appending(path: "writing.json")
        var options = LocalWriter.Options(for: .bonsai)
        options.temperature = 0
        options.answerTokens = 120

        /// 書いている途中の文章。stop 回目で止める。
        func write(_ user: String, stop: Int = .max) async throws -> [String] {
            let log = Log<String>(), control = GenerationControl()
            do {
                _ = try await LocalWriter.generate(
                    model: .bonsai, in: place, prompt: Prompt(system: "abc", user: user), options: options, saved: saved, control: control) {
                        guard case .writing(let text) = $0 else { return }
                        log.add(text)
                        if log.values.count == stop { control.cancel() }
                    }
            } catch is CancellationError {
                #expect(stop != .max)
            } catch LocalWriter.Failure.unfinished {}
            return log.values
        }
        let first = try await write("光", stop: 20)
        #expect(first.count == 20 && FileManager.default.fileExists(atPath: saved.path))
        let again = try await write("音", stop: 1)
        #expect(again[0].count < first[10].count)
        let rest = try await write("光", stop: 1)
        #expect(rest[0].hasPrefix(first[15]))
        // 最後まで書いたら、次は最初から書く
        _ = try await write("光")
        #expect(!FileManager.default.fileExists(atPath: saved.path))
        withExtendedLifetime(folder) {}
    }

    /// 続きを予想してまとめて確かめても、1 つずつ書いた時と同じ文章になる
    @Test func writesTheSameWithGuesses() async throws {
        let folder = try TemporaryFolder(), file = folder.url.appending(path: "a.gguf"), place = folder.url.appending(path: "model")
        let tiny = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../Fixtures/tiny-bonsai.gguf")
        try FileManager.default.copyItem(at: tiny, to: file)
        try LocalModel.bonsai.prepare(file, in: place) { _ in }
        var texts: [String] = []
        for guesses in [false, true] {
            var options = LocalWriter.Options(for: .bonsai)
            options.temperature = 0
            options.answerTokens = 150
            options.cutsLong = true
            options.guesses = guesses
            texts.append(try await LocalWriter.generate(
                model: .bonsai, in: place, prompt: Prompt(system: "abc", user: "光"), options: options, control: GenerationControl()) { _ in })
        }
        #expect(!texts[0].isEmpty && texts[0] == texts[1])
        withExtendedLifetime(folder) {}
    }
}

/// モデルに読ませる短い授業
private struct LightLesson {
    let headings = SubjectTemplate.headings(for: "理科", in: SubjectTemplate.standard)
    let lesson = Lesson(date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date(), marks: [Mark(165)])
    let nextLesson = day("2027-04-15")
    let transcript: Transcript

    init() {
        let lines: [(Double, Speaker, String)] = [
            (0, .teacher, "はい、始めます。今日は教科書の142ページ、光の性質に入ります。"),
            (160, .teacher, "光はまっすぐ進みます。これを光の直進と言います。テストに出すので線を引いてください。"),
            (435, .teacher, "入射角が30度のとき反射角も30度。入射角と反射角は等しい。これを反射の法則と言います。"),
            (560, .student, "先生、でこぼこした物でも同じ角度で反射するんですか。"),
            (568, .teacher, "一つ一つの光は反射の法則どおりです。面の向きがばらばらなので、いろんな方向に反射する。これを乱反射と言います。"),
            (2610, .teacher, "宿題です。ワークの24ページから26ページ、来週の月曜日に集めます。"),
            (2820, .teacher, "次回は凸レンズをやります。定規を持ってきてください。"),
        ]
        transcript = Transcript(utterances: lines.map { Utterance(start: $0.0, end: $0.0 + 20, speaker: $0.1, text: $0.2) }, complete: true)
    }

    var source: MinutesSource {
        PromptBuilder.source(lesson: lesson, transcript: transcript, headings: headings, words: ["反射", "乱反射"], nextLesson: nextLesson)
    }

    func body(of result: MinutesText.Generated) -> String {
        let passages = PromptBuilder.passages(lesson: lesson, transcript: transcript, nextLesson: nextLesson)
        return ScheduleCheck.correct(result.body, passages: passages, on: lesson.date)
    }
}

/// 9B のモデルで実際に議事録を作る。BONSAI_GGUF にモデルの場所がある時だけ行う。
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["BONSAI_GGUF"] != nil))
struct BonsaiWriterTests {
    /// 準備は 1 回だけ行う
    private static let folder = Result {
        let folder = try TemporaryFolder(), file = folder.url.appending(path: "a.gguf")
        try FileManager.default.copyItem(at: URL(filePath: ProcessInfo.processInfo.environment["BONSAI_GGUF"] ?? ""), to: file)
        try LocalModel.bonsai.verify(file)
        try LocalModel.bonsai.prepare(file, in: folder.url.appending(path: "model")) { _ in }
        return folder
    }

    private let model: URL
    private let light = LightLesson()

    init() throws { model = try BonsaiWriterTests.folder.get().url.appending(path: "model") }

    /// 書いた文章と、書き始めるまでの秒数、書き始めてから 1 秒に書いた文字の数
    private func write(_ options: LocalWriter.Options) async throws -> (text: String, wait: Double, speed: Double) {
        let start = Date(), written = Log<Date>()
        let text = try await LocalWriter.generate(
            model: .bonsai, in: model, prompt: PromptBuilder.build(light.source, for: .bonsai), options: options, control: GenerationControl()
        ) { progress in
            if case .writing = progress { written.add(Date()) }
        }
        let first = written.values.first ?? start
        return (text, first.timeIntervalSince(start), Double(text.count) / max(Date().timeIntervalSince(first), 0.001))
    }

    @Test(.timeLimit(.minutes(20))) func writesMinutes() async throws {
        var options = LocalWriter.Options(for: .bonsai)
        options.seed = 1
        let output = try await write(options)
        print(output.text)
        print("議事録: 書き始めるまで \(Int(output.wait))秒、1 秒に \((output.speed * 10).rounded() / 10) 文字")
        let result = try MinutesText.parse(output.text, headings: light.headings, subject: "理科"), body = light.body(of: result)
        #expect(MinutesText.sections(of: body).map(\.heading) == light.headings)
        #expect(body.contains("反射の法則") && body.contains("乱反射") && result.title != "理科の授業")
        #expect(MinutesText.sections(of: body).first { $0.heading == SubjectTemplate.questions }?.lines.first?.hasPrefix("- Q:") == true)
        #expect(HomeworkExtractor.items(in: body).map(\.due) == [day("2027-04-19")])
    }

    /// 続きを予想しながら書いても、同じ文章になる。GPU では、まとめる数で計算の順番が変わるので、後の方は変わることがある。
    @Test(.timeLimit(.minutes(20))) func writesFasterWithGuesses() async throws {
        var results: [(text: String, wait: Double, speed: Double)] = []
        for guesses in [false, true] {
            var options = LocalWriter.Options(for: .bonsai)
            options.temperature = 0
            options.answerTokens = 300
            options.cutsLong = true
            options.guesses = guesses
            results.append(try await write(options))
        }
        let same = results[0].text.commonPrefix(with: results[1].text).count
        print("1 秒に書く文字: 予想なし \((results[0].speed * 10).rounded() / 10)、予想あり \((results[1].speed * 10).rounded() / 10)")
        print("同じだった所: \(results[0].text.count) 文字のうち \(same) 文字")
        #expect(same >= 80)
    }
}

/// 軽いモデルで実際に議事録を作る。MINUTES_GGUF にモデルの場所がある時だけ行う。
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["MINUTES_GGUF"] != nil))
struct LocalWriterTests {
    /// 変換は 1 回だけ行う
    private static let folder = Result {
        let folder = try TemporaryFolder()
        let source = URL(filePath: ProcessInfo.processInfo.environment["MINUTES_GGUF"] ?? "")
        try LocalModel.lfm3.verify(source)
        try LocalModel.lfm3.prepare(source, in: folder.url) { _ in }
        return folder
    }

    private let model: URL

    init() throws { model = try LocalWriterTests.folder.get().url }

    /// GPU がない Mac では 10 分を超えることがある
    @Test(.timeLimit(.minutes(20))) func writesMinutes() async throws {
        var options = LocalWriter.Options(for: .lfm3)
        options.thinkingTokens = 300
        options.seed = 1
        options.isFinished = { MinutesText.isStartingOver($0) }
        let light = LightLesson(), prompt = PromptBuilder.build(light.source, for: .lfm3)
        let start = Date(), log = Log<GenerationProgress>()
        let output = try await LocalWriter.generate(
            model: .lfm3, in: model, prompt: prompt, options: options, control: GenerationControl()) { log.add($0) }
        print(output)
        print("議事録: \(Int(Date().timeIntervalSince(start)))秒")
        let result = try MinutesText.parse(output, headings: light.headings, subject: "理科")
        #expect(MinutesText.sections(of: result.body).map(\.heading).starts(with: ["要点", "授業の流れ"]))
        #expect(result.body.contains("反射の法則"))
        #expect(HomeworkExtractor.items(in: light.body(of: result)).contains { $0.due == day("2027-04-19") })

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
            _ = try await LocalWriter.generate(model: .lfm3, in: model, prompt: short, options: .init(for: .lfm3), control: control) { progress in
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
        let pieces = try await LocalTranscriber.transcribe(audio, weights: weights, options: options, control: GenerationControl()) { ratio, _ in
            log.add(ratio)
        }.pieces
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

    /// 2 人が同時に話している所を、もう 1 度聞く。1 人だけの所で覚えた声を追うと、その人の文だけになる。
    @Test(.timeLimit(.minutes(20))) func followsOneVoice() async throws {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false))
        let tests = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func samples(_ number: Int) throws -> [Float] {
            let reader = try AudioReader(url: tests.appending(path: "Fixtures/speech-\(number).wav"), format: format)
            var samples: [Float] = []
            while let new = try reader.samples() { samples += new }
            return samples
        }
        func strength(_ samples: [Float]) -> Float { (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot() }
        // 初めは 1 人だけ。1 秒あけて、同じ文に、別の人の声を 2 倍の大きさで重ねる。
        let voice = try samples(3), other = try samples(2), scale = 2 * strength(voice) / strength(other)
        let mixed = voice.indices.map { voice[$0] + ($0 < other.count ? other[$0] * scale : 0) }, silence = [Float](repeating: 0, count: 16_000)
        let whole = voice + silence + mixed + silence, peak = max(whole.map(abs).max() ?? 1, 1)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(whole.count)))
        for (index, sample) in whole.enumerated() { buffer.floatChannelData?[0][index] = sample / peak }
        buffer.frameLength = buffer.frameCapacity
        let audio = folder.url.appending(path: "a.caf"), recording = try RecordingFile(url: audio)
        try recording.append(try BufferConverter(from: format, to: RecordingFile.format).convert(buffer))
        try recording.finish()

        let heard = try await LocalTranscriber.transcribe(audio, weights: weights, options: .init(), control: GenerationControl()) { _, _ in }
        let start = Double(voice.count) / 16_000 + 1, end = Double(whole.count) / 16_000
        let parts = [HaasTranscriber.Part(span: start - 0.5..<end, isFollowed: true)]
        let speakers: [VoiceGroups.Speaker?] = heard.pieces.map { $0.end < start ? .teacher : nil }
        let teacher = LocalTranscriber.Voice(
            samples: VoiceTeller.samples(of: speakers, in: heard.pieces), known: nil,
            printer: tests.deletingLastPathComponent().appending(path: "Parts/focus.gguf"))
        func hearAgain(_ voice: LocalTranscriber.Voice?) async throws -> LocalTranscriber.Again {
            let again = try await LocalTranscriber.hearAgain(
                parts, following: voice, in: audio, heard, weights: weights, options: .init(), control: GenerationControl()) { _ in }
            return try #require(again)
        }
        let plain = try await hearAgain(nil), followed = try await hearAgain(teacher)
        #expect(plain.print == nil && followed.print?.count == FocusPrinter.size)
        let texts = [heard, plain.heard, followed.heard].map { ($0.pieces.last?.text ?? "").replacing("、", with: "") }
        // 小さい方の人が言った文と、ちがう字の数。追わない時は、大きい方の声の文になる。
        let sentence = Array("宇宙にある人工衛星は通話を受信してほぼ瞬時にそれを反映します。")
        let mistakes = texts.map { Array($0).difference(from: sentence).count }
        print("重なった声:", texts, mistakes)
        #expect(mistakes[0] > 20 && mistakes[1] > 20 && mistakes[2] <= 4)
    }

    /// 止まった時に書いておいた所から、続きを聞く
    @Test(.timeLimit(.minutes(20))) func continuesAfterStopping() async throws {
        let recording = try RecordingFile(url: folder.url.appending(path: "a.caf"))
        // 初めの 4 つに区切った分を聞き終えた後に止める
        for _ in 0..<5 { try read(as: RecordingFile.format) { try recording.append($0) } }
        try recording.finish()
        let control = GenerationControl(), audio = folder.url.appending(path: "a.caf"), saved = folder.url.appending(path: "hearing.json")
        let heard = Log<SpeechEngine.Piece>()
        await #expect(throws: CancellationError.self) {
            _ = try await LocalTranscriber.transcribe(audio, weights: weights, options: .init(), saved: saved, control: control) { _, pieces in
                pieces.forEach(heard.add)
                if !pieces.isEmpty { control.cancel() }
            }
        }
        let ratios = Log<Double>()
        let pieces = try await LocalTranscriber.transcribe(audio, weights: weights, options: .init(), saved: saved, control: GenerationControl()) { ratio, _ in
            ratios.add(ratio)
        }.pieces
        #expect(!heard.values.isEmpty && Array(pieces.prefix(heard.values.count)) == heard.values)
        #expect(ratios.values.first ?? 0 > 0.3 && pieces.count == 10)
        // 2 つの文と、その後の間を合わせた長さごとに、同じ文が来る
        #expect(zip(pieces, pieces.dropFirst(2)).allSatisfy { abs($1.start - $0.start - 17.84) < 0.5 })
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
