import MinutesCore
import MinutesEngine
import Observation
import UIKit

/// 録音が終わった授業を、圧縮、文字起こし、議事録の順に処理する。
/// 文字起こしと議事録はアプリを開いている間だけ進み、録音中は止める。
@MainActor @Observable
public final class Processor {
    public struct Activity: Equatable {
        public var lessonID: String
        public var label: String
        /// 分からない時は nil
        public var ratio: Double?
        /// 残り時間（「あと約6分」など）
        public var left: String?
    }

    /// 処理している授業の、これまでにできた分
    public struct Draft: Equatable {
        public var lessonID: String
        public var utterances: [Utterance] = []
        /// AI が考えたこと
        public var thinking = ""
        /// 書きかけの議事録
        public var minutes = ""
    }

    public enum Work: Equatable {
        case transcribe
        case summarize(SummaryEngine)
        /// AI に、文字起こしの聞き間違いを直させる
        case fix(SummaryEngine)
        /// もう 1 つのやり方でも聞いて、違う所を見せる
        case compare
        /// 声で、話している人を見分け直す
        case voices
        /// 比べるために、議事録をもう 1 つ書く
        case alternative(SummaryEngine)
    }

    enum Failure: Guided {
        case noAudio
        case noTranscript
        case noKey(SummaryEngine)
        case noModel
        /// 軽くできる所まで軽くしても、最後まで動かなかった
        case tooHeavy
        /// 録音中に、端末内の AI に頼んだ
        case recording
        /// 試しに頼んだ答えが、おかしかった
        case wrong
        /// 比べるための、もう 1 つのやり方がない
        case noSecondWay
        /// 外の AI に送る前に、送る文を確かめてもらう
        case unchecked(SummaryEngine)

        var errorDescription: String? {
            switch self {
            case .noAudio: "音声がありません。"
            case .noTranscript: "声を聞き取れませんでした。"
            case .noKey(let engine): "\(engine.label) の API キーを設定してください。"
            case .noModel: "議事録を作るモデルを入れてください。"
            case .tooHeavy: "メモリが足りず、端末内の AI が最後まで動きませんでした。ほかのアプリを閉じてから、もう一度試してください。"
            case .recording: "録音中は、端末内の AI を使えません。録音が終わってから試してください。"
            case .wrong: "モデルの答えが正しくありませんでした。"
            case .noSecondWay: "比べるには、文字起こしのモデルを入れてください。iPadOS の文字起こしと比べます。"
            case .unchecked(let engine): "\(engine.label) に送る前に、名前が残っていないかを確かめてください。"
            }
        }

        var step: NextStep? {
            switch self {
            case .noAudio: nil
            case .noTranscript: .again
            case .noKey(let engine): engine.step
            case .noModel: .models
            case .tooHeavy: .forgive
            case .recording: nil
            case .wrong: .models
            case .noSecondWay: .models
            case .unchecked: .check
            }
        }
    }

    public private(set) var activity: Activity?
    /// 細かく変わるので、これを見せている所だけが描き直されるように、activity と分けておく
    public private(set) var draft: Draft?
    /// 録音を文字にしている授業
    public private(set) var hearing: String?
    /// 速さとメモリの記録
    public let device: DeviceStore

    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var control: GenerationControl?
    private var requests: [(id: String, work: Work)] = []
    @ObservationIgnored private var encodings: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var isForeground = false
    @ObservationIgnored private var isHeld = false
    /// 処理中に裏へ回った。その時の失敗は、前面に戻ったらやり直す。
    @ObservationIgnored private var wasInBackground = false
    /// 利用者が待っている頼みごとの順番
    @ObservationIgnored private var asking: [UUID] = []
    /// 送る文を確かめるのを待っている処理
    private(set) var unchecked: [String: Work] = [:]

    init(model: AppModel, device: DeviceStore) {
        self.model = model
        self.device = device
        // 充電を始めた時に、待っていた分を始める
        for name in PowerState.changes {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.kick() }
            }
        }
    }

    // MARK: 利用者の操作

    public func request(_ work: Work, for id: String) {
        // 頼まれた時は、最初からやり直す
        if activity?.lessonID != id {
            switch work {
            case .transcribe:
                model.lessons.discard(model.lessons.hearingURL(id))
                // 聞き直すと、別の名前が出てくるかもしれない
                try? model.extras.change(id) { $0.sendChecked = nil }
            case .summarize: model.lessons.discard(model.lessons.writingURL(id))
            case .fix, .compare, .voices, .alternative: break
            }
        }
        requests.removeAll { $0.id == id && $0.work == work }
        requests.append((id, work))
        try? model.lessons.update(id) { $0.fail(nil) }
        kick()
    }

    /// 失敗した授業を、止まった所の続きから、もう一度進める
    func retry(_ id: String) {
        guard let lesson = model.lessons.lessons[id] else { return }
        let work = lesson.stage == .recorded ? Work.transcribe : .summarize(model.settings.engine)
        if !requests.contains(where: { $0.id == id }) { requests.append((id, work)) }
        try? model.lessons.update(id) { $0.fail(nil) }
        kick()
    }

    public func cancel() {
        requests.removeAll()
        if let id = activity?.lessonID { try? model.lessons.update(id) { $0.fail(Trouble("中止しました。", step: .again)) } }
        interrupt()
    }

    func isWaiting(_ id: String) -> Bool { requests.contains { $0.id == id } }

    /// 圧縮している授業
    var encoding: Set<String> { Set(encodings.keys) }

    // MARK: アプリの状態

    func becameActive() {
        isForeground = true
        control?.setPaused(false)
        device.setAway(false)
        kick()
    }

    func leftForeground() {
        isForeground = false
        wasInBackground = true
        control?.setPaused(true)
        device.setAway(true)
    }

    /// 録音の間は処理を止め、モデルのメモリも空ける
    func hold() {
        isHeld = true
        interrupt()
    }

    func release() {
        isHeld = false
        kick()
    }

    private func interrupt() {
        control?.cancel()
        task?.cancel()
    }

    /// この授業の処理をしていたら、止まるまで待つ。録音のファイルを直す前に呼ぶ。
    public func leave(_ id: String) async {
        guard draft?.lessonID == id else { return }
        interrupt()
        while draft?.lessonID == id { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// 起動した時に、前回が処理の途中で終わっていないかを確かめる。
    /// Swift Playground の停止ボタンで止めただけのことが多いので、1 回目は続きからやり直す。
    /// 続けて落ちた時は、メモリ不足の恐れがあるので、軽いやり方に変える。
    func checkLastRun() {
        guard let run = device.change({ $0.recover() }) else { return }
        Journal.write("前回は、\(run.kind.label)（\(run.engine)）の途中でアプリが終了した")
        guard device.record.crashes(of: run) >= 2, run.isAsked || isUnfinished(run.lessonID) else { return }
        if !lighten(run, by: 4), !run.isAsked { try? model.lessons.update(run.lessonID) { $0.fail(Trouble(Failure.tooHeavy)) } }
    }

    private func lighten(_ run: DeviceRecord.Run, by factor: Int) -> Bool {
        let isLighter = device.change { $0.lighten(run, by: factor) }
        Journal.write(isLighter ? "軽いやり方に変える: 一度に聞く数 \(device.record.clips)、使わないモデル \(device.record.tired.sorted())" : "もう軽くできない")
        return isLighter
    }

    /// 頼まれなくても続きから進む授業かどうか
    private func isUnfinished(_ id: String) -> Bool {
        switch model.lessons.lessons[id]?.stage {
        case .recorded: true
        case .transcribed: model.settings.autoSummary && model.library.minutes[id] == nil
        case .recording, .summarized, nil: false
        }
    }

    // MARK: 順番に処理する

    /// 次の処理があれば始める。何度呼んでもよい。
    func kick() {
        guard task == nil, isForeground, !isHeld, asking.isEmpty else { return }
        guard let (id, work) = next() else { return }
        requests.removeAll { $0.id == id && $0.work == work }
        wasInBackground = false
        draft = Draft(lessonID: id)
        KeepAwake.set(.processing, true)
        task = Task {
            var end = DeviceRecord.Run.End.done
            do {
                try await run(work, id: id)
                try model.lessons.update(id) { $0.fail(nil) }
            } catch {
                end = failed(error, id: id, work: work)
            }
            device.finish(end, written: draft?.minutes.count ?? 0)
            activity = nil
            draft = nil
            control = nil
            task = nil
            KeepAwake.set(.processing, false)
            kick()
        }
    }

    /// 失敗した時に、後でやり直すか、軽いやり方に変えるか、理由を残すかを決める
    private func failed(_ error: any Error, id: String, work: Work) -> DeviceRecord.Run.End {
        // 録音や裏へ回ったことで止まった依頼は、後でやり直す
        let stopped = error is CancellationError || Task.isCancelled || wasInBackground
        let isMemory = (error as? any Guided)?.isMemory == true
        if !stopped {
            Journal.write("失敗: \(error.localizedDescription)")
            // 途中までの分は残っているので、軽いやり方で、続きからすぐに進める
            if !isMemory {
                try? model.lessons.update(id) { $0.fail(Trouble(error)) }
            } else if let run = device.record.current, !lighten(run, by: 2) {
                try? model.lessons.update(id) { $0.fail(Trouble(Failure.tooHeavy)) }
            }
        }
        if stopped || isMemory, model.lessons.lessons[id]?.failure == nil, !isAutomatic(id, work) { requests.append((id, work)) }
        return stopped ? .stopped : isMemory ? .memory : .failed
    }

    /// 電池や温度のために、頼まれていない処理を後にしている理由
    var waitReason: String? {
        if PowerState.isHot { return "iPad が冷えると始めます" }
        if PowerState.isLow || (model.settings.onlyWhileCharging && !PowerState.isCharging) { return "充電すると始めます" }
        return nil
    }

    /// この段階の授業を、すぐに処理しない理由
    public func delay(at stage: Lesson.Stage) -> String? {
        stage == .recorded && !canStart(.transcribe) ? "モデルが入ると始めます" : waitReason
    }

    /// 文字起こしのモデルを入れている間は、入り終わるのを待って、それで文字にする
    private func canStart(_ work: Work) -> Bool { work != .transcribe || !model.transcriber.isInstalling }

    private func next() -> (String, Work)? {
        // 録音を切り取ったり合わせたりしている授業は、終わるまで待つ
        let editing = model.editor.working
        if let request = requests.first(where: { canStart($0.work) && editing[$0.id] == nil }) { return (request.id, request.work) }
        guard waitReason == nil else { return nil }
        for lesson in model.lessons.lessons.values.sorted(by: { $0.startedAt < $1.startedAt }) where lesson.failure == nil && editing[lesson.id] == nil {
            for work in [Work.transcribe, .summarize(model.settings.engine)] where canStart(work) && isAutomatic(lesson.id, work) {
                return (lesson.id, work)
            }
        }
        return nil
    }

    /// 頼まれなくても進める処理かどうか
    private func isAutomatic(_ id: String, _ work: Work) -> Bool {
        guard let lesson = model.lessons.lessons[id] else { return false }
        switch work {
        case .transcribe: return lesson.stage == .recorded
        case .summarize(let engine):
            return lesson.stage == .transcribed && model.settings.autoSummary && engine == model.settings.engine
                && model.canSummarize(with: engine) && model.library.minutes[id] == nil
        case .fix, .compare, .voices, .alternative:
            return false
        }
    }

    private func run(_ work: Work, id: String) async throws {
        switch work {
        case .transcribe: try await transcribe(id)
        case .summarize(let engine): try await summarize(id, engine: engine)
        case .fix(let engine): try await fix(id, engine: engine)
        case .compare: try await compare(id)
        case .voices: try await tellVoices(id)
        case .alternative(let engine): try await summarize(id, engine: engine, alternative: true)
        }
    }

    /// ratio は画面に出す割合。hint は、画面には出さないが、残り時間を見積もるための割合。
    private func show(_ id: String, _ label: String, _ ratio: Double? = nil, hint: Double? = nil) {
        // 1% より細かい動きでは描き直さない
        let new = Activity(lessonID: id, label: label, ratio: ratio.map { ($0 * 100).rounded(.down) / 100 }, left: device.left(ratio: ratio ?? hint))
        if new != activity { activity = new }
    }

    // MARK: 利用者が待っている頼みごと

    /// 授業の処理を止めて、先に AI に頼む。止めた処理は、後で続きから進む。
    /// limit は、書く長さの上限（トークン）。端末内の AI は、そこまで書いたら途中でも終える。
    public func ask(
        _ prompt: Prompt, limit: Int = 1500, engine: SummaryEngine? = nil, progress: @escaping @MainActor (GenerationProgress) -> Void = { _ in }
    ) async throws -> String {
        let engine = engine ?? model.settings.engine
        guard engine == .local else {
            guard let key = engine.key.flatMap(Keychain.read) else { throw Failure.noKey(engine) }
            return try await askOutside(prompt, engine: engine, key: key, progress: progress)
        }
        guard let store = model.readyWriter else { throw model.hasTiredWriter ? Failure.tooHeavy : .noModel }
        return try await ask(prompt, of: store, limit: limit, as: DeviceRecord.Run.asked, progress: progress)
    }

    private func askOutside(
        _ prompt: Prompt, engine: SummaryEngine, key: String, progress: @escaping @MainActor (GenerationProgress) -> Void
    ) async throws -> String {
        try model.library.updateNames { $0.detect(in: prompt.user) }
        let names = model.library.names, settings = model.settings
        let masked = Prompt(system: names.mask(prompt.system), user: names.mask(prompt.user))
        let report: @Sendable (GenerationProgress) -> Void = { new in Task { @MainActor in progress(new.map(names.unmask)) } }
        let output: String
        if engine == .groq {
            output = try await GroqWriter(model: settings.groqModel, key: key, progress: report).answer(masked)
        } else if engine == .gemini {
            output = try await GeminiWriter.generate(prompt: masked, model: settings.geminiModel, key: key, progress: report)
        } else {
            output = try await OpenAIWriter.generate(prompt: masked, model: settings.openAIModel, key: key, progress: report)
        }
        return names.unmask(output)
    }

    private func ask(
        _ prompt: Prompt, of store: ModelStore, limit: Int, as purpose: String, progress: @escaping @MainActor (GenerationProgress) -> Void
    ) async throws -> String {
        try await inTurn {
            device.begin(.init(lessonID: purpose, kind: .writing, engine: store.model.name, length: Double(prompt.count)))
            do {
                let output = try await write(prompt, with: store, limit: limit, progress: progress)
                device.finish(.done, written: output.count)
                return output
            } catch {
                endAsking(error)
                throw error
            }
        }
    }

    /// 端末内の AI に書かせる。順番待ちはしないので、授業の処理の中か、inTurn の中で呼ぶ。
    private func write(
        _ prompt: Prompt, with store: ModelStore, limit: Int, progress: @escaping @MainActor (GenerationProgress) -> Void = { _ in }
    ) async throws -> String {
        let control = GenerationControl()
        self.control = control
        var options = LocalWriter.Options(for: store.model.chat ?? .bonsai)
        options.thinkingTokens = 0
        options.answerTokens = limit
        options.cutsLong = true
        let report: @Sendable (GenerationProgress) -> Void = { [weak self] new in
            Task { @MainActor [weak self] in
                if let stage = new.stage { self?.device.move(to: stage) }
                progress(new)
            }
        }
        return try await withTaskCancellationHandler {
            try await LocalWriter.generate(model: store.model, in: store.folder, prompt: prompt, options: options, control: control, progress: report)
        } onCancel: {
            control.cancel()
        }
    }

    /// 授業の処理の中で、選んだ AI に短い文を書かせる
    private func write(_ prompt: Prompt, engine: SummaryEngine, limit: Int) async throws -> String {
        guard engine == .local else {
            guard let key = engine.key.flatMap(Keychain.read) else { throw Failure.noKey(engine) }
            return try await askOutside(prompt, engine: engine, key: key) { _ in }
        }
        guard let store = model.readyWriter else { throw model.hasTiredWriter ? Failure.tooHeavy : .noModel }
        return try await write(prompt, with: store, limit: limit)
    }

    private func endAsking(_ error: any Error) {
        guard let run = device.record.current else { return }
        let isMemory = (error as? any Guided)?.isMemory == true
        if isMemory { _ = lighten(run, by: 2) }
        device.finish(error is CancellationError ? .stopped : isMemory ? .memory : .failed)
    }

    /// 端末内の AI は 1 つずつしか動かせないので、授業の処理を止め、前の頼みごとが終わるのを待ってから始める
    private func inTurn<T>(_ work: () async throws -> T) async throws -> T {
        guard !isHeld else { throw Failure.recording }
        let turn = UUID()
        asking.append(turn)
        KeepAwake.set(.asking, true)
        defer {
            asking.removeAll { $0 == turn }
            control = nil
            if asking.isEmpty { KeepAwake.set(.asking, false) }
            kick()
        }
        if task != nil { interrupt() }
        while task != nil || asking.first != turn { try await Task.sleep(for: .milliseconds(50)) }
        guard !isHeld else { throw Failure.recording }
        return try await work()
    }

    // MARK: 動くかを試す

    /// 入れたモデルに短い仕事をさせて、この iPad で最後まで動くかと、速さを確かめる
    public func tryOut(_ store: ModelStore) async throws {
        guard store.model.chat != nil else { return try await tryHearing(store) }
        let words = "光が鏡に当たると、入射角と反射角は等しい。これを反射の法則と言います。"
        let prompt = Prompt(system: "あなたは日本語の文章を写す係です。", user: "次の文を、1文字も変えずに、そのまま1回だけ書いてください。\n\n\(words)")
        let output = try await ask(prompt, of: store, limit: 80, as: DeviceRecord.Run.trial) { _ in }
        guard output.contains("反射の法則") else { throw Failure.wrong }
    }

    private func tryHearing(_ store: ModelStore) async throws {
        let sample = try await SpeechSample.make("今日は、光の反射について勉強します。鏡に当たった光は、同じ角度で跳ね返ります。")
        defer { try? FileManager.default.removeItem(at: sample.file) }
        let text = try await hear(sample.file, seconds: sample.seconds, with: store, as: DeviceRecord.Run.trial)
        // 声を作れない iPad では、音だけの録音で動くことを確かめる
        if sample.isSpeech, !text.contains("光") { throw Failure.wrong }
    }

    /// 短い録音を、授業の処理より先に文字にする
    func hear(_ file: URL, seconds: Double) async throws -> String {
        if let store = model.readyTranscriber { return try await hear(file, seconds: seconds, with: store, as: DeviceRecord.Run.asked) }
        return try await FileTranscriber.transcribe(file, words: []) { _, _ in }.map(\.text).joined()
    }

    private func hear(_ file: URL, seconds: Double, with store: ModelStore, as purpose: String) async throws -> String {
        try await inTurn {
            let control = GenerationControl()
            self.control = control
            device.begin(.init(lessonID: purpose, kind: .hearing, engine: store.model.name, length: seconds))
            let report: SpeechEngine.Progress = { [weak self] ratio, _ in
                Task { @MainActor [weak self] in if ratio > 0 { self?.device.move(to: .hearing) } }
            }
            do {
                let heard = try await LocalTranscriber.transcribe(
                    file, weights: store.weights, options: .init(group: device.record.clips), control: control, progress: report)
                let text = heard.pieces.map(\.text).joined()
                device.finish(.done, written: text.count)
                return text
            } catch {
                endAsking(error)
                throw error
            }
        }
    }

    // MARK: 圧縮

    /// 録音の直後に呼ぶ。画面ロック中でも進められるだけ進める。
    func compress(_ id: String) async {
        if let running = encodings[id] { return await running.value }
        guard let source = model.lessons.recordingURL(id), let destination = model.lessons.encodedURL(id),
              FileManager.default.fileExists(atPath: source.path) else { return }
        let background = UIApplication.shared.beginBackgroundTask()
        // 失敗しても元の録音が残り、再生も文字起こしもできる
        let encoding = Task.detached(priority: .userInitiated) { () -> Void in try? AudioEncoder.encode(source, to: destination) }
        encodings[id] = encoding
        await encoding.value
        encodings[id] = nil
        UIApplication.shared.endBackgroundTask(background)
        model.scheduleBackup()
    }

    // MARK: 文字起こし

    private func transcribe(_ id: String) async throws {
        guard let lesson = model.lessons.lessons[id] else { return }
        hearing = id
        defer { hearing = nil }
        show(id, "音声を準備しています")
        await compress(id)
        guard let url = model.lessons.audioURL(id) else { throw Failure.noAudio }
        show(id, "文字起こしをしています", 0)
        let glossary = model.settings.glossary
        // その先生がよく使う言葉も、聞き取る手がかりにする
        let hints = glossary.hints(for: lesson.subject, learned: model.teachers.book.words(for: lesson, in: model.settings.timetable))
        let correct = Processor.corrector(glossary, for: lesson)
        let report: SpeechEngine.Progress = { [weak self] ratio, pieces in
            // 数が多いと時間がかかるので、画面を止めないように、ここで直してから渡す
            let utterances = pieces.map(correct)
            Task { @MainActor [weak self] in self?.heard(utterances, ratio, of: id) }
        }
        let pieces: [SpeechEngine.Piece]
        var told: Told?
        if let store = model.readyTranscriber {
            let control = GenerationControl(), saved = model.lessons.hearingURL(id)
            self.control = control
            device.begin(.init(
                lessonID: id, kind: .hearing, engine: store.model.name, length: lesson.duration, isContinued: model.lessons.exists(saved),
                isOnce: model.settings.hearsTwice ? nil : true))
            let options = HaasTranscriber.Options(words: hints, group: device.record.clips)
            var heard = try await LocalTranscriber.transcribe(
                url, weights: store.weights, options: options, saved: saved, control: control, progress: report)
            told = try await tellVoices(heard.pieces, of: lesson, audio: url)
            if model.settings.hearsTwice {
                try await hearAgain(&heard, &told, of: lesson, audio: url, weights: store.weights, options: options, saved: saved)
            }
            pieces = heard.pieces
        } else {
            device.begin(.init(lessonID: id, kind: .hearing, engine: "iPadOS", length: lesson.duration))
            pieces = try await FileTranscriber.transcribe(url, words: hints.map(\.written), progress: report)
            told = try await tellVoices(pieces, of: lesson, audio: url)
        }
        // 待っている間に、科目が変わっていることがある
        let latest = model.lessons.lessons[id] ?? lesson, finish = Processor.corrector(glossary, for: latest)
        var utterances = markingBreaks(await Task.detached(priority: .userInitiated) { pieces.map(finish) }.value, of: latest)
        guard !utterances.isEmpty else { throw Failure.noTranscript }
        utterances = await polish(utterances, of: latest, audio: url)
        var transcript = Transcript(utterances: utterances, complete: true)
        transcript.topics = TopicSplitter.topics(in: utterances)
        if let told { try keep(told, in: &transcript, of: latest) }
        try model.lessons.save(transcript, for: id)
        model.lessons.discard(model.lessons.hearingURL(id))
        try model.lessons.update(id) { $0.stage = model.library.minutes[id] == nil ? .transcribed : .summarized }
    }

    /// 聞き間違いと数字の書き方を直し、話した人を付ける
    private nonisolated static func corrector(_ glossary: Glossary, for lesson: Lesson) -> @Sendable (SpeechEngine.Piece) -> Utterance {
        let words = glossary.words(for: lesson.subject)
        return { piece in
            func fix(_ text: String) -> String { KanjiNumber.arabic(in: glossary.correct(text, subject: lesson.subject), except: words) }
            let text = fix(piece.text), full = piece.full.map(fix)
            // 直した言葉には、もう印を付けない
            let doubts = piece.doubts.filter { text.contains($0) }
            return Utterance(
                start: piece.start, end: piece.end, speaker: lesson.speaker(at: piece.start), text: text,
                full: full == text ? nil : full, doubts: doubts.isEmpty ? nil : doubts)
        }
    }

    /// 古文の本文や英語の文に直す
    private func polish(_ utterances: [Utterance], of lesson: Lesson, audio: URL) async -> [Utterance] {
        var result = utterances
        if lesson.subject.contains("国語") {
            show(lesson.id, "古文と漢文の本文を探しています")
            let heard = result
            result = await Task.detached(priority: .userInitiated) { ClassicalTexts.apply(to: heard) }.value
        }
        if lesson.subject.contains("英語") {
            show(lesson.id, "英語の文を聞き直しています")
            result = await EnglishTranscriber.rewrite(result, audio: audio)
        }
        return result
    }

    // MARK: 話している人を見分ける

    /// 声で見分けた結果
    private struct Told {
        /// 発言ごとの、話した人
        var speakers: [VoiceGroups.Speaker?]
        var people: LessonVoices
        /// 先生の声だけを追うのに使った声紋
        var focus: [Float]?
    }

    private func tellVoices(_ id: String) async throws {
        guard let lesson = model.lessons.lessons[id], var transcript = model.lessons.transcript(id), !transcript.isEmpty else { throw Failure.noTranscript }
        guard let url = model.lessons.audioURL(id) else { throw Failure.noAudio }
        let times = transcript.utterances.map { $0.start...max($0.start, $0.end) }
        guard let told = try await sortVoices(at: times, of: lesson, audio: url) else { return }
        try keep(told, in: &transcript, of: lesson)
        try model.lessons.save(transcript, for: id)
    }

    /// 文字起こしの途中で見分ける。見分けられなくても、文字起こしは使えるので、失敗にはしない。
    private func tellVoices(_ pieces: [SpeechEngine.Piece], of lesson: Lesson, audio: URL) async throws -> Told? {
        guard model.settings.tellsVoices, !pieces.isEmpty else { return nil }
        do {
            return try await sortVoices(at: pieces.map { $0.start...max($0.start, $0.end) }, of: lesson, audio: audio)
        } catch let error where !(error is CancellationError) {
            Journal.write("話している人を見分けられなかった: \(error.localizedDescription)")
            return nil
        }
    }

    /// 声の違いから、先生と生徒を分ける。times は、発言の始まりと終わり。
    private func sortVoices(at times: [ClosedRange<Double>], of lesson: Lesson, audio: URL) async throws -> Told? {
        guard let weights = await model.parts.file(.voices) else { return nil }
        let (control, report) = start(.telling, of: lesson.id, "話している人を見分けています")
        let voices = try await VoiceTeller.listen(audio, to: VoiceTeller.spans(of: times), weights: weights, control: control, progress: report)
        let known = model.teachers.book.voice(for: lesson, in: model.settings.timetable)
        let result = await Task.detached(priority: .userInitiated) { VoiceGroups.sort(voices, teacher: known) }.value
        Journal.write("話している人を見分けた: \(result.people.count)人\(known == nil ? "" : "、先生の声は覚えている")")
        return Told(speakers: result.speakers, people: LessonVoices(result.people))
    }

    /// 短く区切ってもう 1 度聞き、聞き間違いを直す。先生の所では、先生の声だけを追う。聞き直せなければ、前の文のままにする。
    private func hearAgain(
        _ heard: inout LocalTranscriber.Heard, _ told: inout Told?, of lesson: Lesson, audio: URL, weights: URL, options: HaasTranscriber.Options,
        saved: URL?
    ) async throws {
        let speakers = told?.speakers, parts = VoiceTeller.parts(of: speakers, in: heard.pieces)
        guard !parts.isEmpty else { return }
        var voice: LocalTranscriber.Voice?
        if let speakers, let printer = await model.parts.file(.focus) {
            voice = .init(
                samples: VoiceTeller.samples(of: speakers, in: heard.pieces),
                known: model.teachers.book.focus(for: lesson, in: model.settings.timetable), printer: printer)
        }
        let (control, report) = start(.again, of: lesson.id, "短く区切って、もう一度聞いています")
        do {
            guard let again = try await LocalTranscriber.hearAgain(
                parts, following: voice, in: audio, heard, weights: weights, options: options, saved: saved, control: control, progress: report)
            else { return }
            let before = Set(heard.pieces.map(\.text)), changes = again.heard.pieces.filter { !before.contains($0.text) }.count
            Journal.write("もう一度聞いた: \(changes)行が変わった\(again.print == nil ? "" : "、先生の声を追った")")
            if let speakers { told?.speakers = VoiceTeller.carry(speakers, from: heard.pieces, to: again.heard.pieces) }
            told?.focus = again.print
            heard = again.heard
        } catch let error where !(error is CancellationError) {
            Journal.write("もう一度聞けなかった: \(error.localizedDescription)")
        }
    }

    /// 発言に話した人を付け、先生の声と、よく使う言葉を覚える
    private func keep(_ told: Told, in transcript: inout Transcript, of lesson: Lesson) throws {
        transcript.mark(told.speakers, keepsSpeakers: !lesson.speakerChanges.isEmpty)
        try model.lessons.save(told.people, for: lesson.id)
        let marked = transcript, timetable = model.settings.timetable
        try model.teachers.change { $0.learn(lesson, marked, told.people, focus: told.focus, timetable: timetable) }
    }

    /// 次の段階に進み、進み具合を画面に出せるようにする
    private func start(_ stage: DeviceRecord.Stage, of id: String, _ label: String) -> (GenerationControl, @Sendable (Double) -> Void) {
        let control = GenerationControl()
        self.control = control
        device.move(to: stage)
        show(id, label, 0)
        return (control, { [weak self] ratio in
            Task { @MainActor [weak self] in
                guard let self, self.control === control, self.activity?.lessonID == id else { return }
                self.show(id, label, ratio)
            }
        })
    }

    // MARK: 文字起こしを直す

    private func fix(_ id: String, engine: SummaryEngine) async throws {
        guard let lesson = model.lessons.lessons[id], var transcript = model.lessons.transcript(id), !transcript.isEmpty else { throw Failure.noTranscript }
        try waitForCheck(id, engine, .fix(engine))
        let words = model.settings.glossary.words(for: lesson.subject)
        var utterances = transcript.utterances, changed = 0
        let parts = stride(from: 0, to: utterances.count, by: TranscriptFixer.size).map { $0..<min($0 + TranscriptFixer.size, utterances.count) }
        for (number, part) in parts.enumerated() {
            show(id, "AI が聞き間違いを直しています", Double(number) / Double(parts.count))
            let prompt = TranscriptFixer.prompt(for: utterances[part], subject: lesson.subject, words: words)
            let output = try await write(prompt, engine: engine, limit: 1500)
            changed += TranscriptFixer.apply(output, to: &utterances, from: part.lowerBound, count: part.count).count
            // 途中で止まっても、直した所までは残す
            transcript.utterances = utterances
            try model.lessons.save(transcript, for: id)
        }
        Journal.write("AI で聞き間違いを直した: \(changed)行")
    }

    private func compare(_ id: String) async throws {
        guard let lesson = model.lessons.lessons[id], let transcript = model.lessons.transcript(id), !transcript.isEmpty else { throw Failure.noTranscript }
        guard let url = model.lessons.audioURL(id) else { throw Failure.noAudio }
        // 文字起こしのモデルで書いた文を、iPadOS の文字起こしと比べる
        guard model.readyTranscriber != nil else { throw Failure.noSecondWay }
        show(id, "もう 1 つのやり方で聞いています", 0)
        let report: SpeechEngine.Progress = { [weak self] ratio, _ in
            Task { @MainActor [weak self] in self?.show(id, "もう 1 つのやり方で聞いています", ratio) }
        }
        let pieces = try await FileTranscriber.transcribe(url, words: model.settings.glossary.words(for: lesson.subject), progress: report)
        var new = transcript
        new.utterances = TranscriptComparer.attach(pieces.map { .init(start: $0.start, end: $0.end, text: $0.text) }, to: transcript.utterances)
        try model.lessons.save(new, for: id)
        Journal.write("2 つのやり方で聞き比べた: 違う所 \(new.utterances.filter { $0.other != nil }.count)行")
    }

    /// 録音の初めと終わりに入った、休み時間の会話に印を付ける
    private func markingBreaks(_ utterances: [Utterance], of lesson: Lesson) -> [Utterance] {
        guard model.settings.omitsBreaks else { return utterances }
        let length = max(lesson.duration, utterances.last?.end ?? 0)
        return ClassTime.mark(utterances, length: length, scheduled: model.scheduled(lesson), marks: lesson.marks.map(\.time))
    }

    private func heard(_ utterances: [Utterance], _ ratio: Double, of id: String) {
        guard activity?.lessonID == id else { return }
        if ratio > 0 { device.move(to: .hearing) }
        show(id, "文字起こしをしています \(Int(ratio * 100))%", ratio)
        // 別の仕組みで、最初からやり直すことがある
        if ratio == 0 { draft?.utterances = [] }
        if !utterances.isEmpty { draft?.utterances += utterances }
    }

    // MARK: 議事録

    /// alternative なら、今の議事録は変えずに、比べるための議事録を書く
    private func summarize(_ id: String, engine: SummaryEngine, alternative: Bool = false) async throws {
        guard let lesson = model.lessons.lessons[id] else { return }
        guard let transcript = model.lessons.transcript(id), !transcript.isEmpty else { throw Failure.noTranscript }
        try waitForCheck(id, engine, alternative ? .alternative(engine) : .summarize(engine))
        let settings = model.settings
        let library = model.library
        let headings = SubjectTemplate.headings(for: lesson.subject, in: settings.templates)
        let nextLesson = settings.timetable.nextDay(of: lesson.subject, after: lesson.date)
        let source = try self.source(of: lesson, transcript, headings: headings, nextLesson: nextLesson)
        let names = library.names
        let report: @Sendable (GenerationProgress) -> Void = { [weak self] progress in
            Task { @MainActor [weak self] in self?.wrote(progress, of: id, names) }
        }
        // 比べるための議事録は、続きからは書かない
        let output: String, saved = alternative ? nil : model.lessons.writingURL(id)
        func begin(_ name: String) {
            let length = source.lines.reduce(0) { $0 + $1.count }
            device.begin(.init(lessonID: id, kind: .writing, engine: name, length: Double(length), isContinued: model.lessons.exists(saved)))
        }
        switch engine {
        case .local:
            guard let writer = model.readyWriter, let chat = writer.model.chat else { throw model.hasTiredWriter ? Failure.tooHeavy : .noModel }
            begin(writer.model.name)
            let control = GenerationControl()
            self.control = control
            var options = LocalWriter.Options(for: chat)
            if !settings.thinks { options.thinkingTokens = 0 }
            options.isFinished = { MinutesText.isStartingOver($0) }
            output = try await LocalWriter.generate(
                model: writer.model, in: writer.folder, prompt: PromptBuilder.build(source, for: chat), options: options, saved: saved,
                control: control, progress: report)
        case .openAI, .groq, .gemini:
            guard let key = engine.key.flatMap(Keychain.read) else { throw Failure.noKey(engine) }
            begin(engine.label)
            show(id, "\(engine.label) で議事録を書いています")
            let masked = source.map(names.mask)
            if engine == .groq {
                let writer = GroqWriter(model: settings.groqModel, key: key, saved: saved, progress: report)
                output = names.unmask(try await writer.write(masked))
            } else if engine == .gemini {
                let prompt = PromptBuilder.build(masked)
                output = names.unmask(try await GeminiWriter.generate(prompt: prompt, model: settings.geminiModel, key: key, progress: report))
            } else {
                let prompt = PromptBuilder.build(masked)
                output = names.unmask(try await OpenAIWriter.generate(prompt: prompt, model: settings.openAIModel, key: key, progress: report))
            }
        }
        try Task.checkCancellation()
        // 最後まで書いたので、使えない議事録だった時も、次は最初から書く
        model.lessons.discard(saved)

        let result = try MinutesText.parse(output, headings: headings, subject: lesson.subject)
        let passages = PromptBuilder.passages(lesson: lesson, transcript: transcript, nextLesson: nextLesson)
        var body = ScheduleCheck.correct(result.body, passages: passages, on: lesson.date)
        if alternative {
            try model.lessons.save(alternative: MinutesText.Generated(title: result.title, body: body), for: id)
            return
        }
        if settings.linksPrevious, let line = await connection(of: lesson, body: body, engine: engine) {
            body = MinutesText.replacing(SubjectTemplate.connection, with: [line], in: body, after: SubjectTemplate.keyPoints)
        }
        // 作っている間に書かれたメモも残す
        let old = library.minutes[id]
        var minutes = old ?? Minutes(id: id, date: lesson.date, period: lesson.period, subject: lesson.subject, title: "", body: "")
        minutes.title = result.title
        minutes.body = MinutesText.settingMemo(MinutesText.memo(in: old?.body ?? ""), in: body)
        try library.save(minutes, byAI: true)
        // 重要語句と質疑応答から、復習のカードを作る
        _ = try? model.study.add(CardMaker.cards(from: minutes))
        try model.lessons.save(thinking: draft?.thinking ?? "", for: id)
        try model.lessons.update(id) { $0.stage = .summarized }
    }

    /// 議事録を書く AI に読ませるもの。新しく見つけた名前は、名簿に足す。
    private func source(of lesson: Lesson, _ transcript: Transcript, headings: [String], nextLesson: Day?) throws -> MinutesSource {
        let settings = model.settings
        try model.library.updateNames { names in transcript.utterances.forEach { names.detect(in: $0.text) } }
        var source = PromptBuilder.source(
            lesson: lesson, transcript: transcript, headings: headings, words: settings.glossary.words(for: lesson.subject), nextLesson: nextLesson)
        source.length = lesson.length ?? settings.minutesLength
        source.board = model.attachments.boardLines(lesson.id)
        source.request = [settings.templates.first { $0.subject == lesson.subject }?.request ?? "", settings.minutesRequest]
            .filter { !$0.isEmpty }.joined(separator: " ")
        return source
    }

    // MARK: 外の AI に送る文を確かめる

    /// 設定していれば、送る文を見てもらうまで待つ
    private func waitForCheck(_ id: String, _ engine: SummaryEngine, _ work: Work) throws {
        guard engine != .local, model.settings.confirmsSending, model.extras[id].sendChecked != true else { return }
        unchecked[id] = work
        throw Failure.unchecked(engine)
    }

    /// 外の AI に送る文（名前は伏せた後）
    public func outsideText(_ id: String) throws -> String {
        guard let lesson = model.lessons.lessons[id], let transcript = model.lessons.transcript(id), !transcript.isEmpty else { throw Failure.noTranscript }
        let headings = SubjectTemplate.headings(for: lesson.subject, in: model.settings.templates)
        let nextLesson = model.settings.timetable.nextDay(of: lesson.subject, after: lesson.date)
        let source = try self.source(of: lesson, transcript, headings: headings, nextLesson: nextLesson)
        return PromptBuilder.build(source.map(model.library.names.mask)).user
    }

    /// 送る文を見て、よいと言われた
    public func approve(_ id: String) {
        model.attempt { try model.extras.change(id) { $0.sendChecked = true } }
        request(unchecked.removeValue(forKey: id) ?? .summarize(model.settings.engine), for: id)
    }

    /// 同じ科目の前回の議事録と、今日の要点から、つながりを 1、2 文で書く。書けなければ nil。
    private func connection(of lesson: Lesson, body: String, engine: SummaryEngine) async -> String? {
        let previous = model.library.minutes.values
            .filter { $0.subject == lesson.subject && $0.date < lesson.date && $0.id != lesson.id && !MinutesDigest.isDigest($0.id) }
            .max { $0.date < $1.date }
        guard let previous, let points = MinutesText.sections(of: body).first(where: { $0.heading == SubjectTemplate.keyPoints }) else { return nil }
        show(lesson.id, "前回とのつながりを書いています")
        let prompt = MinutesDigest.connectionPrompt(previous: previous, current: points.lines.joined(separator: "\n"), subject: lesson.subject)
        guard let output = try? await write(prompt, engine: engine, limit: 200) else { return nil }
        let line = output.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty && !$0.hasPrefix("#") }
        return line.map { "前回（\(previous.date.label)「\(previous.title)」）から: " + $0 }
    }

    private func wrote(_ progress: GenerationProgress, of id: String, _ names: NameBook) {
        guard activity?.lessonID == id else { return }
        if let stage = progress.stage { device.move(to: stage) }
        show(id, progress.label, progress.ratio, hint: writtenRatio(progress))
        switch progress {
        case .loading, .reading, .waiting: break
        case .thinking(let text, _): draft?.thinking = names.unmask(text)
        case .writing(let text): draft?.minutes = MinutesText.tidy(names.unmask(text))
        }
    }

    /// 前に書いた議事録の長さと比べて、どこまで書いたか
    private func writtenRatio(_ progress: GenerationProgress) -> Double? {
        guard case .writing(let text) = progress, let run = device.record.current else { return nil }
        let length = device.record.last(like: run)?.written ?? 1700
        return min(Double(text.count) / Double(max(length, 1)), 0.95)
    }
}
