import MinutesCore
import MinutesEngine
import MinutesLook
import MinutesTyping
import Observation
import PhotosUI
import SwiftUI
import UIKit

/// アプリ全体の状態と、部品どうしのつなぎ
@MainActor @Observable
public final class AppModel {
    public enum Screen: String, CaseIterable {
        case today, minutes, study, homework, settings
    }

    public let library: Library
    public let lessons: LessonStore
    /// 一問一答のカードと、小テストの結果
    public let study: StudyStore
    /// お気に入り、単元、タグなど、授業ごとの付け足し
    public let extras: ExtrasStore
    /// 板書やプリントの写真、PDF、手書き
    public let attachments: AttachmentStore
    /// 先生ごとに覚えた声と言葉
    public let teachers: TeacherStore
    public let meaning = MeaningIndex()
    /// 全部の授業から集めること
    @ObservationIgnored public let index = LessonIndex()
    public let recorder: Recorder
    /// 議事録を書くモデル。どちらを使うかは設定で選ぶ。
    private let bonsai: ModelStore
    private let lfm3: ModelStore
    /// 授業の後に、録音を文字にするモデル
    public let transcriber: ModelStore
    public let player = Player()
    public let narrator = Narrator()
    public let lock = AppLock()
    /// 初めて開いた時に受け取るファイル
    public let parts: PartStore
    /// この iPad での、速さとメモリの記録
    public let device: DeviceStore
    @ObservationIgnored public private(set) var processor: Processor!
    @ObservationIgnored public private(set) var backup: BackupStore!
    /// もう 1 か所の保存先
    @ObservationIgnored public private(set) var mirror: BackupStore!
    @ObservationIgnored public private(set) var snapshots: SnapshotStore!
    @ObservationIgnored private(set) var dimmer: Dimmer!
    @ObservationIgnored public private(set) var bell: Bell!
    @ObservationIgnored public private(set) var collector: Collector!
    @ObservationIgnored public private(set) var editor: AudioEditor!
    @ObservationIgnored public private(set) var placement: PlacementTest!
    @ObservationIgnored private var hints: TermHints!
    @ObservationIgnored private(set) var look: LookKeeper!

    public var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            attempt { try JSONFile.write(settings, to: settingsFile) }
            AppKeyboard.shared.isEnabled = settings.appKeyboard
            look.update()
            scheduleBackup()
            dimmer.update()
            bell.check()
            processor.kick()
            if settings.notifiesDeadlines != oldValue.notifiesDeadlines { scheduleAlarms() }
        }
    }

    public var screen = Screen.today
    /// 設定で開いているページ
    public var settingsPath: [SettingsPage] = []
    /// 議事録の画面で開いているもの
    public var opened: String?
    public var showsRecorder = false
    /// 外付けのキーボードで、検索欄を選びたい
    public var wantsSearch = false
    /// 最初の案内を出す
    public var showsWelcome = false
    /// 取り込む前の録音。授業を確かめてから保存する。
    public var imports: [ImportedRecording] = []
    public var isImporting = false
    public private(set) var importProblems: [String] = []
    public private(set) var isReadingImports = false
    @ObservationIgnored private var importTask: Task<Void, Never>?
    /// 画面に出す失敗の理由と、次にすること
    public var trouble: Trouble?
    public let wakeTest = WakeTest()
    /// 出ている新しい版。今の版が新しければ nil。
    public private(set) var update: AppVersion?

    // 同期
    public private(set) var isSyncing = false
    public private(set) var lastSync: Date?
    /// サーバーの版。まだ確かめていなければ nil。
    var serverVersion: Int?
    public var syncProblem: String?
    public private(set) var isPaired = Keychain.read(.syncToken) != nil

    @ObservationIgnored private let settingsFile: URL
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var syncAgain = false
    @ObservationIgnored private var alarmTask: Task<Void, Never>?

    public init(documents: URL = .documentsDirectory, data: URL = .applicationSupportDirectory.appending(path: "Minutes")) throws {
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        // なくなったか壊れているファイル。アプリの外の写しから戻す。
        let lost = BackupSource.merged.filter { !BackupFolder.isReadable(data.appending(path: $0)) }
        settingsFile = data.appending(path: "settings.json")
        settings = JSONFile.readOrSetAside(AppSettings.self, at: settingsFile).value ?? AppSettings()
        library = try Library(documents: documents, data: data)
        lessons = try LessonStore(documents: documents)
        study = StudyStore(data: data)
        extras = ExtrasStore(data: data)
        attachments = AttachmentStore(data: data)
        teachers = TeacherStore(data: data)
        bonsai = try ModelStore(.bonsai, data: data)
        lfm3 = try ModelStore(.lfm3, data: data)
        transcriber = try ModelStore(.transcriber, data: data)
        recorder = Recorder(store: lessons)
        device = DeviceStore(data: data)
        parts = PartStore(data: data)
        Journal.shared.open(data.appending(path: "journal.txt"))
        processor = Processor(model: self, device: device)
        let source = BackupSource(documents: documents, data: data)
        backup = BackupStore(model: self, source: source, lost: Set(lost))
        mirror = BackupStore(model: self, source: source, isMirror: true)
        snapshots = SnapshotStore(model: self, source: source)
        dimmer = Dimmer(model: self)
        bell = Bell(model: self)
        collector = Collector(model: self)
        editor = AudioEditor(model: self)
        placement = PlacementTest(model: self)
        hints = TermHints(model: self)
        look = LookKeeper(model: self)

        library.onChange = { [weak self] in
            self?.scheduleSync()
            self?.scheduleBackup()
            self?.scheduleAlarms()
        }
        lessons.onChange = { [weak self] in self?.scheduleBackup() }
        study.onChange = { [weak self] in self?.scheduleBackup() }
        study.onFailure = { [weak self] error in self?.report(error) }
        extras.onChange = { [weak self] in self?.scheduleBackup() }
        attachments.onChange = { [weak self] in self?.scheduleBackup() }
        recorder.onFinish = { [weak self] lesson in self?.finished(lesson) }
        for store in models { store.onFinish = { [weak self, weak store] in self?.installed(store) } }
        AppKeyboard.shared.start(data: data)
        AppKeyboard.shared.use(dictionary: parts[.kana])
        parts.onArrival = { [weak self] in
            AppKeyboard.shared.use(dictionary: self?.parts[.kana])
            self?.look.addFonts()
        }
        AppKeyboard.shared.onLearn = { [weak self] in self?.scheduleBackup() }
        AppKeyboard.shared.onBegin = { [weak self] in self?.hints.refresh() }
        AppKeyboard.shared.isEnabled = settings.appKeyboard
        update = (try? JSONFile.read(AppVersion.self, at: versionFile)).flatMap { $0.isNew ? $0 : nil }
        if settings.locksApp { lock.lock() }
        Journal.write("起動: 版 \(AppVersion.build)、\(DeviceStore.model)、iPadOS \(UIDevice.current.systemVersion)")
        processor.checkLastRun()
        finishOldRecordings()
    }

    /// 変わった分を、アプリの外の保存先に写す
    func scheduleBackup() {
        backup.schedule()
        mirror.schedule()
    }

    /// 失敗したら理由を画面に出す
    public func attempt(_ action: () throws -> Void) {
        do { try action() } catch { report(error) }
    }

    public func report(_ error: any Error) {
        if error is CancellationError { return }
        trouble = Trouble(error)
        Journal.write("できなかった: \(error.localizedDescription)")
    }

    // MARK: 失敗の後にすること

    public func show(_ page: SettingsPage) {
        settingsPath = [page]
        screen = .settings
    }

    /// id は、失敗した授業
    public func take(_ step: NextStep, for id: String? = nil) {
        switch step {
        case .again:
            if let id { processor.retry(id) }
        case .forgive:
            device.change { $0.forgive() }
            if let id { processor.retry(id) } else { processor.kick() }
        case .models: show(.models)
        case .openAIKey: show(.openAI)
        case .groqKey: show(.groq)
        case .geminiKey: show(.gemini)
        case .storage: show(.storage)
        case .server: show(.mcp)
        case .check:
            if let id { open(id) }
        case .engine, .folder:
            settingsPath = []
            screen = .settings
        case .permission:
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
    }

    // MARK: 新しい版

    private var versionFile: URL { settingsFile.deletingLastPathComponent().appending(path: "version.json") }

    /// 新しい版が出ていないかを見る。出ていれば true。
    @discardableResult
    public func checkVersion() async throws -> Bool {
        let latest = try await AppVersion.latest()
        try JSONFile.write(latest, to: versionFile)
        update = latest.isNew ? latest : nil
        return latest.isNew
    }

    /// 1 日に 1 回だけ見る
    private func checkVersionDaily() {
        let key = "versionChecked", today = Day().description
        guard UserDefaults.standard.string(forKey: key) != today else { return }
        Task {
            guard (try? await checkVersion()) != nil else { return }
            UserDefaults.standard.set(today, forKey: key)
        }
    }

    /// 次の版が出るまで、知らせない
    public func skipUpdate() {
        update = nil
        try? FileManager.default.removeItem(at: versionFile)
    }

    // MARK: アプリの状態

    public func phaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            lock.returned()
            finishOldRecordings()
            recorder.becameActive()
            for store in models { store.becameActive() }
            parts.fetch()
            processor.becameActive()
            backup.becameActive()
            mirror.becameActive()
            snapshots.becameActive()
            KeepAwake.refresh()
            dimmer.becameActive()
            look.becameActive()
            bell.start()
            collector.collect()
            scheduleSync(after: .zero)
            scheduleAlarms()
            checkVersionDaily()
            deleteOldAudio()
        case .inactive:
            bell.stop()
            processor.leftForeground()
            dimmer.brighten()
        case .background:
            lock.left()
            if settings.locksApp { lock.lock() }
            bell.stop()
            placement.stop()
            wakeTest.left(idle: dimmer.idle)
            recorder.enteredBackground(idle: dimmer.idle)
            processor.leftForeground()
            let time = BackgroundTime()
            Task {
                await study.writeAnswers()
                time.end()
            }
            backup.enteredBackground()
            mirror.enteredBackground()
        @unknown default:
            break
        }
    }

    // MARK: 録音

    /// 途中で終わった録音のうち、まだ授業中で続きから録れるもの
    public var resumable: Lesson? {
        guard !recorder.isActive else { return nil }
        return lessons.lessons.values.filter { $0.stage == .recording && ($0.autoStopAt ?? .distantPast) > Date() }
            .max { $0.startedAt < $1.startedAt }
    }

    public func record(subject: String, period: Int?) {
        let now = Date()
        let day = Day(now)
        var end = now.addingTimeInterval(TimeInterval(90 * 60))
        if let period, let scheduled = settings.timetable.end(of: period, on: day)?.addingTimeInterval(TimeInterval(settings.stopMargin * 60)), scheduled > now {
            end = scheduled
        }
        start(Lesson(date: day, period: period, subject: subject, startedAt: now, autoStopAt: end))
    }

    /// 今使っている科目。録音中の授業、開いている授業、今の時限の順に見る。
    var currentSubject: String? {
        if let id = recorder.isActive ? recorder.lesson?.id : screen == .minutes ? opened : nil,
           let subject = lessons.lessons[id]?.subject ?? library.minutes[id]?.subject { return subject }
        let now = Date()
        guard let number = settings.timetable.period(at: now)?.number else { return nil }
        return settings.timetable.slots(on: Day(now)).first { $0.id == number }?.subject
    }

    /// 外付けのキーボードから、今の時限の授業を録音する
    public func recordCurrent() {
        let now = Date()
        guard !recorder.isActive else {
            showsRecorder = true
            return
        }
        guard let number = settings.timetable.period(at: now)?.number,
              let slot = settings.timetable.slots(on: Day(now)).first(where: { $0.id == number })
        else {
            trouble = Trouble("今は授業の時間ではありません。「今日」で科目を選んで録音してください。")
            return
        }
        record(subject: slot.subject, period: number)
    }

    public func start(_ lesson: Lesson) {
        placement.stop()
        player.unload()
        processor.hold()
        backup.hold()
        mirror.hold()
        let options = recordingOptions(for: lesson)
        Task {
            do {
                try await recorder.start(lesson, options: options)
                showsRecorder = true
                SplitTranscriber.askPermission()
            } catch {
                report(error)
                if !recorder.isActive { releaseAll() }
            }
        }
    }

    private func recordingOptions(for lesson: Lesson) -> Recorder.Options {
        let glossary = settings.glossary, subject = lesson.subject
        var options = Recorder.Options()
        options.transcribes = settings.liveTranscription
        options.rests = settings.restsWhenQuiet
        if let period = lesson.period, let end = settings.timetable.end(of: period, on: lesson.date), end > Date() { options.classEnd = end }
        options.words = glossary.hints(for: subject, learned: teachers.book.words(for: lesson, in: settings.timetable)).map(\.written)
        options.correct = { glossary.correct($0, subject: subject) }
        return options
    }

    private func finished(_ lesson: Lesson) {
        showsRecorder = false
        bell.check()
        Task {
            await processor.compress(lesson.id)
            if !recorder.isActive {
                releaseAll()
                collector.collect()
            }
        }
    }

    /// 録音の間に止めていたことを再開する
    private func releaseAll() {
        backup.release()
        mirror.release()
        processor.release()
    }

    /// 録音中か圧縮中で、まだファイルが変わっている授業のフォルダ
    var busyFolders: Set<String> {
        var ids = processor.encoding.union(editor.working.keys)
        if let id = recorder.lesson?.id { ids.insert(id) }
        return Set(ids.compactMap { lessons.folderName($0) })
    }

    /// 時間割の授業の始まりと終わり（録音の始めからの秒数）
    func scheduled(_ lesson: Lesson) -> ClosedRange<Double>? {
        guard let period = lesson.period, let range = settings.timetable.range(of: period, on: lesson.date) else { return nil }
        return range.lowerBound.timeIntervalSince(lesson.startedAt)...range.upperBound.timeIntervalSince(lesson.startedAt)
    }

    /// 休み時間を除いた、授業の始まりと終わりの見当
    public func classRange(of lesson: Lesson, in transcript: Transcript) -> ClosedRange<Double> {
        ClassTime.range(in: transcript.utterances, length: lesson.duration, scheduled: scheduled(lesson))
    }

    /// 録音中に落ちた授業を、そこまでの録音で終える
    public func finish(_ lesson: Lesson) {
        attempt {
            guard let url = lessons.recordingURL(lesson.id), FileManager.default.fileExists(atPath: url.path) else {
                // 圧縮まで終わっていれば音声は揃っている
                if lessons.audioURL(lesson.id) == nil { try lessons.delete(lesson.id) } else { try lessons.update(lesson.id) { $0.stage = .recorded } }
                return
            }
            let file = try RecordingFile(url: url)
            let seconds = file.seconds
            try file.finish()
            guard seconds > 1 else { return try lessons.delete(lesson.id) }
            try lessons.update(lesson.id) {
                $0.duration = seconds
                $0.endedAt = $0.startedAt.addingTimeInterval(seconds)
                $0.stage = .recorded
            }
        }
        processor.kick()
    }

    private func finishOldRecordings() {
        guard !recorder.isActive else { return }
        let resumable = resumable
        for lesson in lessons.lessons.values where lesson.stage == .recording && lesson.id != resumable?.id { finish(lesson) }
    }

    // MARK: 取り込み

    /// 取り込む前の録音の、名前と読み方
    private struct ImportSource {
        var name: String
        var read: @MainActor () async throws -> ImportedRecording
    }

    /// ボイスメモなどで録った音声や動画を読み、どの授業かを時間割から推測する
    public func readImports(_ files: [URL]) {
        gather(files.map { file in ImportSource(name: file.lastPathComponent) { try await ImportedRecording.read(file) } })
    }

    /// 「取り込み」のフォルダにあって、どの授業か分からなかった録音
    public func readImports(_ items: [Inbox.Item]) {
        let collector: Collector = self.collector
        gather(items.map { item in ImportSource(name: item.name) { try await collector.open(item) } })
    }

    /// 運んできたファイル
    public func readImports(_ files: [PickedFile]) {
        gather(files.map { file in ImportSource(name: file.copy.name) { try await ImportedRecording.read(file.copy) } })
    }

    /// 「写真」で選んだ動画
    public func readImports(_ videos: [PhotosPickerItem]) {
        gather(videos.map { video in
            ImportSource(name: "動画") {
                guard let file = try await video.loadTransferable(type: PickedFile.self) else { throw ImportedRecording.Failure.unreadable }
                return try await ImportedRecording.read(file.copy)
            }
        })
    }

    private func gather(_ sources: [ImportSource]) {
        guard !sources.isEmpty else { return }
        discardImports()
        isImporting = true
        isReadingImports = true
        importTask = Task {
            for source in sources {
                do {
                    var recording = try await source.read()
                    // 読んでいる間にやめた
                    if Task.isCancelled { return recording.discard() }
                    guessLesson(for: &recording)
                    recording.joins = partner(of: recording) != nil
                    imports.append(recording)
                } catch {
                    if Task.isCancelled { return }
                    importProblems.append("\(source.name): \(error.localizedDescription)")
                }
            }
            isReadingImports = false
        }
    }

    /// 時間割から、どの授業かを推測する。確かな時は true。
    @discardableResult
    func guessLesson(for recording: inout ImportedRecording) -> Bool {
        guard let guess = settings.timetable.guess(recordedAt: recording.startedAt, seconds: recording.seconds) else { return false }
        recording.startedAt = guess.start
        recording.period = guess.slot.period.number
        recording.subject = guess.slot.subject
        return guess.isSure
    }

    /// 同じ時間の授業が、もうあるか
    public func hasLesson(like recording: ImportedRecording) -> Bool {
        let day = Day(recording.startedAt)
        if let current = recorder.lesson, current.date == day, current.period == recording.period { return true }
        return entries.contains { $0.date == day && $0.period == recording.period }
    }

    /// 同じ時間に録った録音。2 つを合わせると、片方で聞こえない所を補える。
    public func partner(of recording: ImportedRecording) -> Lesson? {
        guard let period = recording.period else { return nil }
        let day = Day(recording.startedAt)
        return lessons.lessons.values.first { $0.date == day && $0.period == period && $0.stage != .recording && lessons.audioURL($0.id) != nil }
    }

    /// ほかの iPad で録った録音を、この授業の録音と合わせる
    public func join(_ file: URL, to id: String) {
        Task {
            do {
                var recording = try await ImportedRecording.read(file)
                if let lesson = lessons.lessons[id] {
                    // 合わせられなかった時に、同じ授業の別の録音として残す
                    recording.startedAt = lesson.startedAt
                    recording.period = lesson.period
                    recording.subject = lesson.subject
                }
                try editor.join(recording, to: id)
            } catch {
                report(error)
            }
        }
    }

    public func saveImports() {
        for recording in imports {
            attempt {
                if recording.joins, let partner = partner(of: recording) {
                    try editor.join(recording, to: partner.id)
                } else {
                    try save(recording)
                }
                if let item = recording.item { Task { try? await collector.clear(item) } }
            }
        }
        discardImports()
    }

    /// 取り込む録音を、授業として保存する
    @discardableResult
    public func save(_ recording: ImportedRecording) throws -> Lesson {
        var lesson = Lesson(
            date: Day(recording.startedAt), period: recording.period, subject: recording.subject, startedAt: recording.startedAt,
            endedAt: recording.startedAt.addingTimeInterval(recording.seconds), duration: recording.seconds)
        lesson.source = recording.item?.key
        try lessons.save(lesson)
        do {
            guard let audio = lessons.encodedURL(lesson.id) else { throw CocoaError(.fileNoSuchFile) }
            try FileManager.default.moveItem(at: recording.audio, to: audio)
            try lessons.update(lesson.id) { $0.stage = .recorded }
        } catch {
            try lessons.delete(lesson.id)
            throw error
        }
        // 一時的に置いた場所
        recording.discard()
        SplitTranscriber.askPermission()
        processor.kick()
        return lessons.lessons[lesson.id] ?? lesson
    }

    public func discardImports() {
        importTask?.cancel()
        importTask = nil
        isReadingImports = false
        for recording in imports { recording.discard() }
        imports = []
        importProblems = []
    }

    // MARK: 一覧

    /// 一覧に出す1件。議事録がまだなくても、録音があれば出す。
    public struct Entry: Identifiable, Hashable {
        public var id: String
        public var date: Day
        public var period: Int?
        public var subject: String
        /// 議事録がまだなければ空。鍵がかかっていれば、題名の代わり。
        public var title: String
    }

    /// 新しい日付から。同じ日は時限の順。
    public var entries: [Entry] {
        let written = library.minutes.values.map { minutes -> Entry in
            let title = isShut(minutes.id) ? AppModel.shutTitle : minutes.title
            return Entry(id: minutes.id, date: minutes.date, period: minutes.period, subject: minutes.subject, title: title)
        }
        let unwritten = lessons.lessons.values.filter { library.minutes[$0.id] == nil && $0.id != recorder.lesson?.id }
            .map { Entry(id: $0.id, date: $0.date, period: $0.period, subject: $0.subject, title: "") }
        return (written + unwritten).sorted { a, b in
            a.date == b.date ? (a.period ?? 99, a.id) < (b.period ?? 99, b.id) : a.date > b.date
        }
    }

    /// 処理の状況。終わっていて問題もなければ nil。
    public func status(of id: String) -> String? {
        if let activity = processor.activity, activity.lessonID == id { return activity.label }
        if processor.isWaiting(id) { return "順番待ち" }
        guard let lesson = lessons.lessons[id] else { return nil }
        if let failure = lesson.failure { return failure }
        let reason = processor.delay(at: lesson.stage).map { "（\($0)）" } ?? ""
        switch lesson.stage {
        case .recording: return "録音の途中"
        case .recorded: return "文字起こし待ち\(reason)"
        case .transcribed: return library.minutes[id] == nil ? "議事録待ち\(reason)" : nil
        case .summarized: return nil
        }
    }

    // MARK: 宿題の知らせ

    /// 宿題が変わった時に、締切の知らせを入れ直す
    func scheduleAlarms() {
        alarmTask?.cancel()
        let homework = Array(library.homework.values), isOn = settings.notifiesDeadlines
        // 知らせを使っていない時は、許可も聞かない
        guard isOn || UserDefaults.standard.bool(forKey: "alarmsUsed") else { return }
        UserDefaults.standard.set(true, forKey: "alarmsUsed")
        alarmTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { await DeadlineNotifier.update(homework, isOn: isOn) }
        }
    }

    /// 宿題を終えた時と、やり直した時。終えた日を残す。
    public func setDone(_ item: Homework, _ done: Bool) {
        var item = item
        item.done = done
        attempt {
            try library.save(item)
            try study.change { data in
                var finished = data.finished ?? [:]
                finished[item.id] = done ? Day() : nil
                data.finished = finished
            }
        }
    }

    // MARK: 再生

    /// time を渡すと、そこから再生する
    public func play(_ id: String, from time: Double? = nil) {
        // 再生用の設定に切り替えると録音が止まってしまう
        guard !recorder.isActive else { return trouble = Trouble("録音中は再生できません。") }
        guard let url = lessons.audioURL(id) else { return trouble = Trouble("この授業の音声はありません。") }
        narrator.stop()
        attempt {
            try player.load(id, url: url)
            player.clearSegments()
            try player.play(from: time)
        }
    }

    /// 先生が強調した所と、録音中の印の所だけを、つなげて聞く
    public func playHighlights(_ id: String) {
        guard !recorder.isActive, let url = lessons.audioURL(id), let lesson = lessons.lessons[id] else { return }
        let transcript = lessons.transcript(id) ?? Transcript()
        let times = EmphasisFinder.find(in: transcript, marks: lesson.marks).map(\.time) + lesson.marks.map(\.time)
        let segments = Highlights.segments(times, length: lesson.duration)
        guard !segments.isEmpty else { return trouble = Trouble("この授業には、大事な所の印がありません。") }
        narrator.stop()
        attempt {
            try player.load(id, url: url)
            try player.play(segments: segments)
        }
    }

    /// まだカードにしていない議事録から、カードを作る
    public func refreshCards() async {
        let cards = await index.cards(in: library.minutes.values.filter { !MinutesDigest.isDigest($0.id) })
        if !Task.isCancelled { attempt { try study.add(cards) } }
    }

    // MARK: 議事録

    public func canSummarize(with engine: SummaryEngine) -> Bool {
        guard let key = engine.key else { return readyWriter != nil }
        return Keychain.read(key) != nil
    }

    public func open(_ id: String) {
        opened = id
        screen = .minutes
    }

    /// 議事録と録音の両方を消す
    public func delete(_ id: String) {
        if player.lessonID == id { player.unload() }
        if opened == id { opened = nil }
        attempt {
            if library.minutes[id] != nil { try library.delete(.minutes, id: id) }
            if lessons.lessons[id] != nil { try lessons.delete(id) }
            attachments.removeAll(id)
            try teachers.change { $0.forget(lesson: id) }
        }
    }

    // MARK: 片づける

    /// 設定した日数がたち、議事録までできている授業のうち、音声が残っているもの
    public var oldAudio: [Lesson] {
        guard settings.audioDays > 0 else { return [] }
        let today = Day()
        return lessons.lessons.values.filter { lesson in
            lesson.stage == .summarized && library.minutes[lesson.id] != nil && lesson.date.days(until: today) >= settings.audioDays
                && player.lessonID != lesson.id && lessons.audioURL(lesson.id) != nil
        }
    }

    public func deleteOldAudio() {
        let old = oldAudio
        guard !old.isEmpty else { return }
        attempt { for lesson in old { try lessons.deleteAudio(lesson.id) } }
        Journal.write("古い音声を消した: \(old.count)件")
    }

    /// 入っているが、いまの設定では使わないモデル
    public var idleModels: [ModelStore] {
        let writer = writer, isWriterReady = writer.state == .ready && !isTired(writer)
        return models.filter { store in
            guard store.state == .ready else { return false }
            return isTired(store) || (isWriterReady && store.model.chat != nil && store !== writer)
        }
    }

    // MARK: 保存先から戻す

    /// 保存先から戻ったファイルを読み、混ぜて戻すファイルは今あるものに足す
    func absorb(_ files: [String: Data]) throws {
        func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? { files[name].flatMap { try? JSONDecoder().decode(type, from: $0) } }
        try lessons.load()
        try library.absorb(homework: read([String: Homework].self, "homework.json") ?? [:], names: read(NameBook.self, "names.json") ?? NameBook())
        if let old = read(AppSettings.self, "settings.json") { settings.fill(from: old) }
        if let words = read([TypingMemory.Word].self, "typing.json") { AppKeyboard.shared.remember(words) }
        if let old = read(StudyData.self, "study.json") { try study.absorb(old) }
        if let old = read([String: LessonExtra].self, "extras.json") { try extras.absorb(old) }
        attachments.load()
        processor.kick()
    }

    // MARK: 端末内のモデル

    public var models: [ModelStore] { [bonsai, lfm3, transcriber] }

    /// 設定で選んだ、議事録を書くモデル
    public var writer: ModelStore {
        switch settings.writer {
        case .bonsai: bonsai
        case .lfm3: lfm3
        }
    }

    /// 今すぐ使える、議事録を書くモデル。選んだモデルを入れ終わるまでと、この iPad では最後まで動かなかった時は、もう 1 つの方を使う。
    public var readyWriter: ModelStore? { [writer, bonsai, lfm3].first { $0.state == .ready && !isTired($0) } }

    /// 録音を文字にするモデル。入っていないか、この iPad では最後まで動かなかった時は nil で、iPadOS の文字起こしを使う。
    var readyTranscriber: ModelStore? { transcriber.state == .ready && !isTired(transcriber) ? transcriber : nil }

    public func isTired(_ store: ModelStore) -> Bool { device.record.tired.contains(store.model.name) }

    /// 入れ終わったモデルが、この iPad で動くかを確かめてから、待っていた授業に使う
    private func installed(_ store: ModelStore?) {
        guard let store, store.state == .ready, device.record.trial(of: store.model.name) == nil else { return processor.kick() }
        Task {
            do { try await processor.tryOut(store) } catch { Journal.write("試しに動かして失敗: \(error.localizedDescription)") }
            processor.kick()
        }
    }

    /// 入っているが、この iPad では最後まで動かなかった、議事録を書くモデルがある
    public var hasTiredWriter: Bool { [bonsai, lfm3].contains { $0.state == .ready && isTired($0) } }

    public func delete(_ store: ModelStore) {
        attempt { try store.delete() }
        backup.dropModel(store.folder)
    }

    // MARK: 同期

    public var client: SyncClient? {
        guard let url = settings.serverURL, let token = Keychain.read(.syncToken) else { return nil }
        return SyncClient(baseURL: url, token: token)
    }

    public func connect(to address: String, password: String) async throws {
        guard let url = SyncClient.address(address) else { throw SyncError.badAddress }
        let pairing = try await SyncClient.pair(url, password: password, name: UIDevice.current.name)
        try Keychain.write(.syncToken, pairing.token)
        if settings.serverURL != url { try library.resetSync() }
        settings.serverURL = url
        settings.deviceID = pairing.deviceId
        isPaired = true
        syncProblem = nil
        await sync()
    }

    /// 端末の登録を消す。サーバーにある議事録は残る。
    public func disconnect() async {
        if let client, let id = settings.deviceID { try? await client.removeDevice(id) }
        attempt { try Keychain.write(.syncToken, nil) }
        settings.deviceID = nil
        isPaired = false
        syncProblem = nil
    }

    /// 続けて編集した時にまとめて送るよう、少し待ってから同期する
    public func scheduleSync(after delay: Duration = .seconds(3)) {
        guard isPaired else { return }
        syncTask?.cancel()
        syncTask = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { await sync() }
        }
    }

    public func sync() async {
        guard let client else { return }
        if isSyncing {
            syncAgain = true
            return
        }
        isSyncing = true
        // 途中で新しい予約に取り消されないよう、別の Task で最後まで行う
        await Task {
            do {
                repeat {
                    syncAgain = false
                    try await SyncEngine(library: library, api: client).run()
                } while syncAgain
                lastSync = Date()
                syncProblem = nil
                await syncExtras(client)
            } catch {
                syncProblem = error.localizedDescription
            }
        }.value
        isSyncing = false
    }

    public func decideDelete(_ minutes: Minutes, approve: Bool) async {
        guard let client else { return }
        if approve, player.lessonID == minutes.id { player.unload() }
        do {
            try await SyncEngine(library: library, api: client).decideDelete(.minutes, id: minutes.id, approve: approve)
        } catch {
            report(error)
        }
    }

    /// AI が削除を求めている議事録
    public var deleteRequests: [Minutes] {
        library.sync.minutes.filter { $0.value.deleteRequested && !$0.value.deleted }.compactMap { library.minutes[$0.key] }
            .sorted { $0.date > $1.date }
    }
}
