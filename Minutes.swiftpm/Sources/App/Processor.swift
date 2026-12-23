import Observation
import UIKit

/// 録音が終わった授業を、圧縮、文字起こし、議事録の順に処理する。
/// 文字起こしと議事録はアプリを開いている間だけ進み、録音中は止める。
@MainActor @Observable
final class Processor {
    struct Activity: Equatable {
        var lessonID: String
        var label: String
        /// 分からない時は nil
        var ratio: Double?
    }

    /// 処理している授業の、これまでにできた分
    struct Draft: Equatable {
        var lessonID: String
        var utterances: [Utterance] = []
        /// AI が考えたこと
        var thinking = ""
        /// 書きかけの議事録
        var minutes = ""
    }

    enum Work: Equatable {
        case transcribe
        case summarize(SummaryEngine)
    }

    enum Failure: LocalizedError {
        case noAudio
        case noTranscript
        case noKey(SummaryEngine)
        case noModel

        var errorDescription: String? {
            switch self {
            case .noAudio: "音声がありません。"
            case .noTranscript: "声を聞き取れませんでした。"
            case .noKey(let engine): "\(engine.label) の API キーを設定してください。"
            case .noModel: "議事録を作るモデルを入れてください。"
            }
        }
    }

    private(set) var activity: Activity?
    /// 細かく変わるので、これを見せている所だけが描き直されるように、activity と分けておく
    private(set) var draft: Draft?
    /// 録音を文字にしている授業
    private(set) var hearing: String?

    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var control: GenerationControl?
    private var requests: [(id: String, work: Work)] = []
    @ObservationIgnored private var encodings: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var isForeground = false
    @ObservationIgnored private var isHeld = false
    /// 処理中に裏へ回った。その時の失敗は、前面に戻ったらやり直す。
    @ObservationIgnored private var wasInBackground = false

    init(model: AppModel) {
        self.model = model
        // 充電を始めた時に、待っていた分を始める
        for name in PowerState.changes {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.kick() }
            }
        }
    }

    // MARK: 利用者の操作

    func request(_ work: Work, for id: String) {
        // 頼まれた時は、最初からやり直す
        if activity?.lessonID != id { model.lessons.discard(work == .transcribe ? model.lessons.hearingURL(id) : model.lessons.writingURL(id)) }
        requests.removeAll { $0.id == id && $0.work == work }
        requests.append((id, work))
        try? model.lessons.update(id) { $0.failure = nil }
        kick()
    }

    func cancel() {
        requests.removeAll()
        if let id = activity?.lessonID { try? model.lessons.update(id) { $0.failure = "中止しました。" } }
        interrupt()
    }

    func isWaiting(_ id: String) -> Bool { requests.contains { $0.id == id } }

    /// 圧縮している授業
    var encoding: Set<String> { Set(encodings.keys) }

    // MARK: アプリの状態

    func becameActive() {
        isForeground = true
        control?.setPaused(false)
        if activity != nil { crashMark = activity?.lessonID }
        kick()
    }

    func leftForeground() {
        isForeground = false
        wasInBackground = true
        control?.setPaused(true)
        // 裏にいる間に終了させられるのは異常ではない
        crashMark = nil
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

    /// 起動した時に、前回が処理の途中で終わっていないかを確かめる。
    /// Swift Playground の停止ボタンで止めただけのことが多いので、1 回目は続きからやり直す。
    /// 続けて終わった時は、メモリ不足で落ちている恐れがあるので、自動では繰り返さない。
    func checkLastRun() {
        guard let id = crashMark else { return lastCrash = nil }
        crashMark = nil
        if lastCrash != id, isUnfinished(id) { return lastCrash = id }
        lastCrash = nil
        try? model.lessons.update(id) { $0.failure = "前回、処理の途中でアプリが終了しました。メモリ不足の可能性があります。ほかのアプリを閉じてからやり直してください。" }
    }

    /// 頼まれなくても続きから進む授業かどうか
    private func isUnfinished(_ id: String) -> Bool {
        switch model.lessons.lessons[id]?.stage {
        case .recorded: true
        case .transcribed: model.settings.autoSummary && model.library.minutes[id] == nil
        case .recording, .summarized, nil: false
        }
    }

    /// いま処理している授業。処理中にアプリが終わると残る。
    private var crashMark: String? {
        get { UserDefaults.standard.string(forKey: "processing") }
        set { UserDefaults.standard.set(newValue, forKey: "processing") }
    }

    /// 前回の処理の途中で終わったため、いまやり直している授業
    private var lastCrash: String? {
        get { UserDefaults.standard.string(forKey: "retrying") }
        set { UserDefaults.standard.set(newValue, forKey: "retrying") }
    }

    // MARK: 順番に処理する

    /// 次の処理があれば始める。何度呼んでもよい。
    func kick() {
        guard task == nil, isForeground, !isHeld else { return }
        guard let (id, work) = next() else { return }
        requests.removeAll { $0.id == id && $0.work == work }
        wasInBackground = false
        crashMark = id
        draft = Draft(lessonID: id)
        KeepAwake.set(.processing, true)
        task = Task {
            do {
                try await run(work, id: id)
                try model.lessons.update(id) { $0.failure = nil }
            } catch {
                let stopped = error is CancellationError || Task.isCancelled || wasInBackground
                if !stopped { try? model.lessons.update(id) { $0.failure = error.localizedDescription } }
                // 録音や裏へ回ったことで止まった依頼は、後でやり直す
                if stopped, model.lessons.lessons[id]?.failure == nil, !isAutomatic(id, work) { requests.append((id, work)) }
            }
            activity = nil
            draft = nil
            control = nil
            crashMark = nil
            if lastCrash == id { lastCrash = nil }
            task = nil
            KeepAwake.set(.processing, false)
            kick()
        }
    }

    /// 電池や温度のために、頼まれていない処理を後にしている理由
    var waitReason: String? {
        if PowerState.isHot { return "iPad が冷えると始めます" }
        if PowerState.isLow || (model.settings.onlyWhileCharging && !PowerState.isCharging) { return "充電すると始めます" }
        return nil
    }

    /// この段階の授業を、すぐに処理しない理由
    func delay(at stage: Lesson.Stage) -> String? {
        stage == .recorded && !canStart(.transcribe) ? "モデルが入ると始めます" : waitReason
    }

    /// 文字起こしのモデルを入れている間は、入り終わるのを待って、それで文字にする
    private func canStart(_ work: Work) -> Bool { work != .transcribe || !model.transcriber.isInstalling }

    private func next() -> (String, Work)? {
        if let request = requests.first(where: { canStart($0.work) }) { return (request.id, request.work) }
        guard waitReason == nil else { return nil }
        for lesson in model.lessons.lessons.values.sorted(by: { $0.startedAt < $1.startedAt }) where lesson.failure == nil {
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
        }
    }

    private func run(_ work: Work, id: String) async throws {
        switch work {
        case .transcribe: try await transcribe(id)
        case .summarize(let engine): try await summarize(id, engine: engine)
        }
    }

    private func show(_ id: String, _ label: String, _ ratio: Double? = nil) {
        // 1% より細かい動きでは描き直さない
        let new = Activity(lessonID: id, label: label, ratio: ratio.map { ($0 * 100).rounded(.down) / 100 })
        if new != activity { activity = new }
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
        model.backup.schedule()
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
        let correct = Processor.corrector(glossary, for: lesson)
        let report: SpeechEngine.Progress = { [weak self] ratio, pieces in
            // 数が多いと時間がかかるので、画面を止めないように、ここで直してから渡す
            let utterances = pieces.map(correct)
            Task { @MainActor [weak self] in self?.heard(utterances, ratio, of: id) }
        }
        let pieces: [SpeechEngine.Piece]
        if model.transcriber.state == .ready {
            let control = GenerationControl()
            self.control = control
            let options = HaasTranscriber.Options(words: glossary.hints(for: lesson.subject))
            pieces = try await LocalTranscriber.transcribe(
                url, weights: model.transcriber.weights, options: options, saved: model.lessons.hearingURL(id), control: control, progress: report)
        } else {
            pieces = try await FileTranscriber.transcribe(url, words: glossary.words(for: lesson.subject), progress: report)
        }
        // 待っている間に、科目が変わっていることがある
        let utterances = pieces.map(Processor.corrector(glossary, for: model.lessons.lessons[id] ?? lesson))
        guard !utterances.isEmpty else { throw Failure.noTranscript }
        try model.lessons.save(Transcript(utterances: utterances, complete: true), for: id)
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

    private func heard(_ utterances: [Utterance], _ ratio: Double, of id: String) {
        guard activity?.lessonID == id else { return }
        show(id, "文字起こしをしています \(Int(ratio * 100))%", ratio)
        // 別の仕組みで、最初からやり直すことがある
        if ratio == 0 { draft?.utterances = [] }
        if !utterances.isEmpty { draft?.utterances += utterances }
    }

    // MARK: 議事録

    private func summarize(_ id: String, engine: SummaryEngine) async throws {
        guard let lesson = model.lessons.lessons[id] else { return }
        guard let transcript = model.lessons.transcript(id), !transcript.isEmpty else { throw Failure.noTranscript }
        let settings = model.settings
        let library = model.library
        try library.updateNames { names in transcript.utterances.forEach { names.detect(in: $0.text) } }

        let headings = SubjectTemplate.headings(for: lesson.subject, in: settings.templates)
        let nextLesson = settings.timetable.nextDay(of: lesson.subject, after: lesson.date)
        let source = PromptBuilder.source(
            lesson: lesson, transcript: transcript, headings: headings, words: settings.glossary.words(for: lesson.subject), nextLesson: nextLesson)
        let names = library.names
        let report: @Sendable (GenerationProgress) -> Void = { [weak self] progress in
            Task { @MainActor [weak self] in self?.wrote(progress, of: id, names) }
        }
        let output: String, saved = model.lessons.writingURL(id)
        switch engine {
        case .local:
            guard let writer = model.readyWriter, let chat = writer.model.chat else { throw Failure.noModel }
            let control = GenerationControl()
            self.control = control
            var options = LocalWriter.Options(for: chat)
            if !settings.thinks { options.thinkingTokens = 0 }
            options.isFinished = { MinutesText.isStartingOver($0) }
            output = try await LocalWriter.generate(
                model: writer.model, in: writer.folder, prompt: PromptBuilder.build(source, for: chat), options: options, saved: saved,
                control: control, progress: report)
        case .openAI, .groq:
            guard let key = engine.key.flatMap(Keychain.read) else { throw Failure.noKey(engine) }
            show(id, "\(engine.label) で議事録を書いています")
            let masked = source.map(names.mask)
            if engine == .groq {
                let writer = GroqWriter(model: settings.groqModel, key: key, saved: saved, progress: report)
                output = names.unmask(try await writer.write(masked))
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
        let body = ScheduleCheck.correct(result.body, passages: passages, on: lesson.date)
        // 作っている間に書かれたメモも残す
        let old = library.minutes[id]
        var minutes = old ?? Minutes(id: id, date: lesson.date, period: lesson.period, subject: lesson.subject, title: "", body: "")
        minutes.title = result.title
        minutes.body = MinutesText.settingMemo(MinutesText.memo(in: old?.body ?? ""), in: body)
        try library.save(minutes, byAI: true)
        try model.lessons.save(thinking: draft?.thinking ?? "", for: id)
        try model.lessons.update(id) { $0.stage = .summarized }
    }

    private func wrote(_ progress: GenerationProgress, of id: String, _ names: NameBook) {
        guard activity?.lessonID == id else { return }
        show(id, progress.label, progress.ratio)
        switch progress {
        case .loading, .reading, .waiting: break
        case .thinking(let text, _): draft?.thinking = names.unmask(text)
        case .writing(let text): draft?.minutes = MinutesText.tidy(names.unmask(text))
        }
    }
}
