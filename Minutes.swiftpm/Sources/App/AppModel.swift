import Observation
import SwiftUI
import UIKit

/// アプリ全体の状態と、部品どうしのつなぎ
@MainActor @Observable
final class AppModel {
    enum Screen: Hashable {
        case today, minutes, homework, settings
    }

    let library: Library
    let lessons: LessonStore
    let recorder: Recorder
    /// 議事録を書くモデル。どちらを使うかは設定で選ぶ。
    private let bonsai: ModelStore
    private let lfm3: ModelStore
    /// 授業の後に、録音を文字にするモデル
    let transcriber: ModelStore
    let player = Player()
    /// この iPad での、速さとメモリの記録
    let device: DeviceStore
    @ObservationIgnored private(set) var processor: Processor!
    @ObservationIgnored private(set) var backup: BackupStore!
    @ObservationIgnored private(set) var dimmer: Dimmer!

    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            attempt { try JSONFile.write(settings, to: settingsFile) }
            AppKeyboard.shared.isEnabled = settings.appKeyboard
            backup.schedule()
            dimmer.update()
            processor.kick()
        }
    }

    var screen = Screen.today
    /// 設定で開いているページ
    var settingsPath: [SettingsPage] = []
    /// 議事録の画面で開いているもの
    var opened: String?
    var showsRecorder = false
    /// 取り込む前の録音。授業を確かめてから保存する。
    var imports: [ImportedRecording] = []
    private(set) var importProblems: [String] = []
    private(set) var isReadingImports = false
    @ObservationIgnored private var importTask: Task<Void, Never>?
    /// 画面に出す失敗の理由と、次にすること
    var trouble: Trouble?
    let wakeTest = WakeTest()
    /// 出ている新しい版。今の版が新しければ nil。
    private(set) var update: AppVersion?

    // 同期
    private(set) var isSyncing = false
    private(set) var lastSync: Date?
    private(set) var syncProblem: String?
    private(set) var isPaired = Keychain.read(.syncToken) != nil

    @ObservationIgnored private let settingsFile: URL
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var syncAgain = false

    init(documents: URL = .documentsDirectory, data: URL = .applicationSupportDirectory.appending(path: "Minutes")) throws {
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        // なくなったか壊れているファイル。アプリの外の写しから戻す。
        let lost = BackupSource.merged.filter { !BackupFolder.isReadable(data.appending(path: $0)) }
        settingsFile = data.appending(path: "settings.json")
        settings = JSONFile.readOrSetAside(AppSettings.self, at: settingsFile).value ?? AppSettings()
        library = try Library(documents: documents, data: data)
        lessons = try LessonStore(documents: documents)
        bonsai = try ModelStore(.bonsai, data: data)
        lfm3 = try ModelStore(.lfm3, data: data)
        transcriber = try ModelStore(.transcriber, data: data)
        recorder = Recorder(store: lessons)
        device = DeviceStore(data: data)
        Journal.shared.open(data.appending(path: "journal.txt"))
        processor = Processor(model: self, device: device)
        backup = BackupStore(model: self, source: BackupSource(documents: documents, data: data), lost: Set(lost))
        dimmer = Dimmer(model: self)

        library.onChange = { [weak self] in
            self?.scheduleSync()
            self?.backup.schedule()
        }
        lessons.onChange = { [weak self] in self?.backup.schedule() }
        recorder.onFinish = { [weak self] lesson in self?.finished(lesson) }
        for store in models { store.onFinish = { [weak self, weak store] in self?.installed(store) } }
        AppKeyboard.shared.start(data: data)
        AppKeyboard.shared.onLearn = { [weak self] in self?.backup.schedule() }
        AppKeyboard.shared.isEnabled = settings.appKeyboard
        update = (try? JSONFile.read(AppVersion.self, at: versionFile)).flatMap { $0.isNew ? $0 : nil }
        Journal.write("起動: 版 \(AppVersion.build)、\(DeviceStore.model)、iPadOS \(UIDevice.current.systemVersion)")
        processor.checkLastRun()
        finishOldRecordings()
    }

    /// 失敗したら理由を画面に出す
    func attempt(_ action: () throws -> Void) {
        do { try action() } catch { report(error) }
    }

    func report(_ error: any Error) {
        if error is CancellationError { return }
        trouble = Trouble(error)
        Journal.write("できなかった: \(error.localizedDescription)")
    }

    // MARK: 失敗の後にすること

    func show(_ page: SettingsPage) {
        settingsPath = [page]
        screen = .settings
    }

    /// id は、失敗した授業
    func take(_ step: NextStep, for id: String? = nil) {
        switch step {
        case .again:
            if let id { processor.retry(id) }
        case .forgive:
            device.change { $0.forgive() }
            if let id { processor.retry(id) } else { processor.kick() }
        case .models: show(.models)
        case .openAIKey: show(.openAI)
        case .groqKey: show(.groq)
        case .storage: show(.storage)
        case .server: show(.mcp)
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
    func checkVersion() async throws -> Bool {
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
    func skipUpdate() {
        update = nil
        try? FileManager.default.removeItem(at: versionFile)
    }

    // MARK: アプリの状態

    func phaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            finishOldRecordings()
            recorder.becameActive()
            for store in models { store.becameActive() }
            processor.becameActive()
            backup.becameActive()
            KeepAwake.refresh()
            dimmer.becameActive()
            scheduleSync(after: .zero)
            checkVersionDaily()
            deleteOldAudio()
        case .inactive:
            processor.leftForeground()
            dimmer.brighten()
        case .background:
            wakeTest.left(idle: dimmer.idle)
            recorder.enteredBackground(idle: dimmer.idle)
            processor.leftForeground()
            backup.enteredBackground()
        @unknown default:
            break
        }
    }

    // MARK: 録音

    /// 途中で終わった録音のうち、まだ授業中で続きから録れるもの
    var resumable: Lesson? {
        guard !recorder.isActive else { return nil }
        return lessons.lessons.values.filter { $0.stage == .recording && ($0.autoStopAt ?? .distantPast) > Date() }
            .max { $0.startedAt < $1.startedAt }
    }

    func record(subject: String, period: Int?) {
        let now = Date()
        let day = Day(now)
        var end = now.addingTimeInterval(TimeInterval(90 * 60))
        if let period, let scheduled = settings.timetable.end(of: period, on: day)?.addingTimeInterval(TimeInterval(settings.stopMargin * 60)), scheduled > now {
            end = scheduled
        }
        start(Lesson(date: day, period: period, subject: subject, startedAt: now, autoStopAt: end))
    }

    func start(_ lesson: Lesson) {
        player.unload()
        processor.hold()
        backup.hold()
        let glossary = settings.glossary
        Task {
            do {
                try await recorder.start(
                    lesson, transcribe: settings.liveTranscription, words: glossary.words(for: lesson.subject),
                    correct: { glossary.correct($0, subject: lesson.subject) })
                showsRecorder = true
                SplitTranscriber.askPermission()
            } catch {
                report(error)
                if !recorder.isActive { releaseAll() }
            }
        }
    }

    private func finished(_ lesson: Lesson) {
        showsRecorder = false
        Task {
            await processor.compress(lesson.id)
            if !recorder.isActive { releaseAll() }
        }
    }

    /// 録音の間に止めていたことを再開する
    private func releaseAll() {
        backup.release()
        processor.release()
    }

    /// 録音中か圧縮中で、まだファイルが変わっている授業のフォルダ
    var busyFolders: Set<String> {
        var ids = processor.encoding
        if let id = recorder.lesson?.id { ids.insert(id) }
        return Set(ids.compactMap { lessons.folderName($0) })
    }

    /// 録音中に落ちた授業を、そこまでの録音で終える
    func finish(_ lesson: Lesson) {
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

    /// ボイスメモなどで録った音声を読み、どの授業かを時間割から推測する
    func readImports(_ files: [URL]) {
        discardImports()
        isReadingImports = true
        importTask = Task {
            for file in files {
                do {
                    var recording = try await ImportedRecording.read(file)
                    // 読んでいる間にやめた
                    if Task.isCancelled { return recording.discard() }
                    if let guess = settings.timetable.guess(recordedAt: recording.startedAt, seconds: recording.seconds) {
                        recording.startedAt = guess.start
                        recording.period = guess.slot.period.number
                        recording.subject = guess.slot.subject
                    }
                    imports.append(recording)
                } catch {
                    if Task.isCancelled { return }
                    importProblems.append("\(file.lastPathComponent): \(error.localizedDescription)")
                }
            }
            isReadingImports = false
        }
    }

    func saveImports() {
        for recording in imports {
            let lesson = Lesson(
                date: Day(recording.startedAt), period: recording.period, subject: recording.subject, startedAt: recording.startedAt,
                endedAt: recording.startedAt.addingTimeInterval(recording.seconds), duration: recording.seconds)
            attempt {
                try lessons.save(lesson)
                do {
                    guard let audio = lessons.encodedURL(lesson.id) else { throw CocoaError(.fileNoSuchFile) }
                    try FileManager.default.moveItem(at: recording.audio, to: audio)
                    try lessons.update(lesson.id) { $0.stage = .recorded }
                } catch {
                    try lessons.delete(lesson.id)
                    throw error
                }
            }
        }
        discardImports()
        SplitTranscriber.askPermission()
        processor.kick()
    }

    func discardImports() {
        importTask?.cancel()
        importTask = nil
        isReadingImports = false
        for recording in imports { recording.discard() }
        imports = []
        importProblems = []
    }

    // MARK: 一覧

    /// 一覧に出す1件。議事録がまだなくても、録音があれば出す。
    struct Entry: Identifiable, Hashable {
        var id: String
        var date: Day
        var period: Int?
        var subject: String
        /// 議事録がまだなければ空
        var title: String
    }

    /// 新しい日付から。同じ日は時限の順。
    var entries: [Entry] {
        let written = library.minutes.values.map { Entry(id: $0.id, date: $0.date, period: $0.period, subject: $0.subject, title: $0.title) }
        let unwritten = lessons.lessons.values.filter { library.minutes[$0.id] == nil && $0.id != recorder.lesson?.id }
            .map { Entry(id: $0.id, date: $0.date, period: $0.period, subject: $0.subject, title: "") }
        return (written + unwritten).sorted { a, b in
            a.date == b.date ? (a.period ?? 99, a.id) < (b.period ?? 99, b.id) : a.date > b.date
        }
    }

    /// 処理の状況。終わっていて問題もなければ nil。
    func status(of id: String) -> String? {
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

    // MARK: 再生

    /// time を渡すと、そこから再生する
    func play(_ id: String, from time: Double? = nil) {
        // 再生用の設定に切り替えると録音が止まってしまう
        guard !recorder.isActive else { return trouble = Trouble("録音中は再生できません。") }
        guard let url = lessons.audioURL(id) else { return trouble = Trouble("この授業の音声はありません。") }
        attempt {
            try player.load(id, url: url)
            try player.play(from: time)
        }
    }

    // MARK: 議事録

    func canSummarize(with engine: SummaryEngine) -> Bool {
        guard let key = engine.key else { return readyWriter != nil }
        return Keychain.read(key) != nil
    }

    func open(_ id: String) {
        opened = id
        screen = .minutes
    }

    /// 議事録と録音の両方を消す
    func delete(_ id: String) {
        if player.lessonID == id { player.unload() }
        if opened == id { opened = nil }
        attempt {
            if library.minutes[id] != nil { try library.delete(.minutes, id: id) }
            if lessons.lessons[id] != nil { try lessons.delete(id) }
        }
    }

    // MARK: 片づける

    /// 設定した日数がたち、議事録までできている授業のうち、音声が残っているもの
    var oldAudio: [Lesson] {
        guard settings.audioDays > 0 else { return [] }
        let today = Day()
        return lessons.lessons.values.filter { lesson in
            lesson.stage == .summarized && library.minutes[lesson.id] != nil && lesson.date.days(until: today) >= settings.audioDays
                && player.lessonID != lesson.id && lessons.audioURL(lesson.id) != nil
        }
    }

    func deleteOldAudio() {
        let old = oldAudio
        guard !old.isEmpty else { return }
        attempt { for lesson in old { try lessons.deleteAudio(lesson.id) } }
        Journal.write("古い音声を消した: \(old.count)件")
    }

    /// 入っているが、いまの設定では使わないモデル
    var idleModels: [ModelStore] {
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
        processor.kick()
    }

    // MARK: 端末内のモデル

    var models: [ModelStore] { [bonsai, lfm3, transcriber] }

    /// 設定で選んだ、議事録を書くモデル
    var writer: ModelStore {
        switch settings.writer {
        case .bonsai: bonsai
        case .lfm3: lfm3
        }
    }

    /// 今すぐ使える、議事録を書くモデル。選んだモデルを入れ終わるまでと、この iPad では最後まで動かなかった時は、もう 1 つの方を使う。
    var readyWriter: ModelStore? { [writer, bonsai, lfm3].first { $0.state == .ready && !isTired($0) } }

    /// 録音を文字にするモデル。入っていないか、この iPad では最後まで動かなかった時は nil で、iPadOS の文字起こしを使う。
    var readyTranscriber: ModelStore? { transcriber.state == .ready && !isTired(transcriber) ? transcriber : nil }

    func isTired(_ store: ModelStore) -> Bool { device.record.tired.contains(store.model.name) }

    /// 入れ終わったモデルが、この iPad で動くかを確かめてから、待っていた授業に使う
    private func installed(_ store: ModelStore?) {
        guard let store, store.state == .ready, device.record.trial(of: store.model.name) == nil else { return processor.kick() }
        Task {
            do { try await processor.tryOut(store) } catch { Journal.write("試しに動かして失敗: \(error.localizedDescription)") }
            processor.kick()
        }
    }

    /// 入っているが、この iPad では最後まで動かなかった、議事録を書くモデルがある
    var hasTiredWriter: Bool { [bonsai, lfm3].contains { $0.state == .ready && isTired($0) } }

    func delete(_ store: ModelStore) {
        attempt { try store.delete() }
        backup.dropModel(store.folder)
    }

    // MARK: 同期

    var client: SyncClient? {
        guard let url = settings.serverURL, let token = Keychain.read(.syncToken) else { return nil }
        return SyncClient(baseURL: url, token: token)
    }

    func connect(to address: String, password: String) async throws {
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
    func disconnect() async {
        if let client, let id = settings.deviceID { try? await client.removeDevice(id) }
        attempt { try Keychain.write(.syncToken, nil) }
        settings.deviceID = nil
        isPaired = false
        syncProblem = nil
    }

    /// 続けて編集した時にまとめて送るよう、少し待ってから同期する
    func scheduleSync(after delay: Duration = .seconds(3)) {
        guard isPaired else { return }
        syncTask?.cancel()
        syncTask = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { await sync() }
        }
    }

    func sync() async {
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
            } catch {
                syncProblem = error.localizedDescription
            }
        }.value
        isSyncing = false
    }

    func decideDelete(_ minutes: Minutes, approve: Bool) async {
        guard let client else { return }
        if approve, player.lessonID == minutes.id { player.unload() }
        do {
            try await SyncEngine(library: library, api: client).decideDelete(.minutes, id: minutes.id, approve: approve)
        } catch {
            report(error)
        }
    }

    /// AI が削除を求めている議事録
    var deleteRequests: [Minutes] {
        library.sync.minutes.filter { $0.value.deleteRequested && !$0.value.deleted }.compactMap { library.minutes[$0.key] }
            .sorted { $0.date > $1.date }
    }
}
