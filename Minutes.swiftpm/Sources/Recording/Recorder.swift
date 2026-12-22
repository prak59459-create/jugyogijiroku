import AVFoundation
import Observation
import UIKit

/// 授業1回分の録音。録音を最優先にし、文字起こしなどの失敗では止めない。
@MainActor @Observable
final class Recorder {
    enum State {
        case idle, recording, paused
        /// 通話などで止められた
        case interrupted

        var label: String {
            switch self {
            case .idle: ""
            case .recording: "録音中"
            case .paused: "一時停止中"
            case .interrupted: "録音が止まっています"
            }
        }
    }

    enum LiveState: Equatable {
        case off, starting, running
        case savingPower
        case failed(String)
    }

    private(set) var state = State.idle
    private(set) var lesson: Lesson?
    /// 画面に出す長さ。電池のため、秒が変わった時だけ書き換える。
    private(set) var seconds = 0.0
    private(set) var level: Float = 0
    /// 録音中の文字起こしで確定した分と、まだ変わる分
    private(set) var utterances: [Utterance] = []
    private(set) var pending = ""
    private(set) var live = LiveState.off
    private(set) var problem: String?

    /// 録音が終わった時に呼ぶ
    @ObservationIgnored var onFinish: (Lesson) -> Void = { _ in }

    @ObservationIgnored private let store: LessonStore
    @ObservationIgnored private var capture: AudioCapture?
    @ObservationIgnored private var transcriber: LiveTranscriber?
    @ObservationIgnored private var liveTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// 録音した長さ
    @ObservationIgnored private var time = 0.0 {
        didSet { if Int(time) != Int(seconds) { seconds = time } }
    }
    /// 画面を暗くしている
    @ObservationIgnored private var isDimmed = false
    /// 録音したままアプリを離れた時刻
    @ObservationIgnored private var leftAt: Date?
    @ObservationIgnored private var wasLocked = false
    @ObservationIgnored private var words: [String] = []
    @ObservationIgnored private var correct: (String) -> String = { $0 }

    init(store: LessonStore) {
        self.store = store
    }

    var isActive: Bool { state != .idle }
    var speaker: Speaker { lesson?.speakerChanges.last?.speaker ?? .teacher }

    // MARK: 操作

    /// 録音を始める。途中で終わった録音なら、続きから書き足す。
    func start(_ lesson: Lesson, transcribe: Bool, words: [String], correct: @escaping (String) -> String) async throws {
        guard state == .idle else { throw RecorderError.busy }
        guard await AVAudioApplication.requestRecordPermission() else { throw RecorderError.denied }
        guard state == .idle else { throw RecorderError.busy }
        guard Storage.free > 300_000_000 else { throw RecorderError.noSpace }

        let isNew = store.lessons[lesson.id] == nil
        try store.save(lesson)
        guard let url = store.recordingURL(lesson.id) else { throw CocoaError(.fileNoSuchFile) }
        do {
            try activateSession()
            let capture = try AudioCapture(
                url: url,
                onChunk: { [weak self] chunk in
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(chunk) } }
                },
                onFailure: { [weak self] error in
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.fail(error) } }
                })
            time = capture.seconds
            try capture.start()
            self.capture = capture
        } catch {
            // 録音できなかった新しい授業は残さない。前の録音がある時は消さない。
            if isNew { try? store.delete(lesson.id) }
            throw error
        }

        self.lesson = lesson
        self.words = words
        self.correct = correct
        utterances = store.transcript(lesson.id)?.utterances ?? []
        pending = ""
        problem = nil
        state = .recording
        KeepAwake.set(.recording, true)
        observe()
        live = .off
        if transcribe { startLive() }
    }

    func pause() {
        guard state == .recording else { return }
        capture?.stop()
        state = .paused
        level = 0
    }

    func resume() {
        guard state == .paused || state == .interrupted else { return }
        do {
            try activateSession()
            try capture?.start()
            state = .recording
            problem = nil
        } catch {
            state = .interrupted
            problem = "録音を再開できません。\(error.localizedDescription)"
        }
    }

    func mark() {
        change { $0.marks.append(time) }
    }

    func setSpeaker(_ speaker: Speaker) {
        guard speaker != self.speaker else { return }
        change { $0.speakerChanges.append(.init(time: time, speaker: speaker)) }
    }

    func stop() {
        guard var lesson, let capture else { return }
        // 画面ロック中でも、保存が終わるまで動けるようにする
        let task = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(task) }

        lesson.duration = (try? capture.finish()) ?? time
        lesson.endedAt = Date()
        lesson.stage = .recorded
        keepPending(until: lesson.duration)
        try? store.save(Transcript(utterances: utterances), for: lesson.id)
        do { try store.save(lesson) } catch { problem = error.localizedDescription }

        stopLive(.off)
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        KeepAwake.set(.recording, false)
        self.capture = nil
        self.lesson = nil
        leftAt = nil
        state = .idle
        time = 0
        level = 0
        utterances = []
        pending = ""
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        onFinish(lesson)
    }

    /// Swift Playground のアプリは、裏にいる間マイクを使えない。止めておき、戻った時に続きから録る。
    /// idle は、最後に画面に触ってからの秒数。
    func enteredBackground(idle: TimeInterval) {
        guard state == .recording else { return }
        capture?.stop()
        state = .interrupted
        level = 0
        leftAt = Date()
        // 触らないまま、自動ロックで選べる時間（2、5、10、15分）がちょうど過ぎていれば、自動ロックで消えている
        wasLocked = [120, 300, 600, 900].contains { abs(idle - $0) < 10 }
    }

    /// アプリが前面に戻った時に呼ぶ
    func becameActive() {
        stopIfOver()
        if state == .interrupted { resume() }
        if state == .recording, let leftAt {
            let length = Clock.text(Date().timeIntervalSince(leftAt))
            problem = wasLocked
                ? "自動ロックで画面が消え、\(length) の間は録音できていません。iPad の 設定 > 画面表示と明るさ > 自動ロック を「なし」にするか、ボイスメモで録ってください。"
                : "アプリを離れていた \(length) の間は、録音できていません。"
        }
        leftAt = nil
    }

    // MARK: 録音中

    private func receive(_ chunk: AudioCapture.Chunk) {
        guard isActive else { return }
        time = chunk.end
        if !isDimmed { level = chunk.level }
        transcriber?.feed(chunk.buffer, start: chunk.start)
        stopIfOver()
    }

    private func stopIfOver() {
        if let end = lesson?.autoStopAt, Date() >= end { stop() }
    }

    private func fail(_ error: Error) {
        guard state == .recording else { return }
        capture?.stop()
        state = .interrupted
        level = 0
        problem = "録音を書き込めません。\(error.localizedDescription)"
    }

    private func change(_ edit: (inout Lesson) -> Void) {
        guard var lesson else { return }
        edit(&lesson)
        self.lesson = lesson
        do { try store.save(lesson) } catch { problem = error.localizedDescription }
    }

    private func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        // ほかのアプリが音を出しても録音が止まらないよう、混ぜて使う設定にする
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers])
        try? session.setPrefersNoInterruptionsFromSystemAlerts(true)
        try session.setActive(true)
    }

    // MARK: 録音中の文字起こし

    private func startLive() {
        guard liveTask == nil, transcriber == nil else { return }
        if savesPower {
            live = .savingPower
            return
        }
        live = .starting
        liveTask = Task {
            let transcriber = LiveTranscriber()
            do {
                try await transcriber.start(words: words) { [weak self] piece in self?.add(piece) } onFailure: { [weak self] error in
                    self?.stopLive(.failed(error.localizedDescription))
                }
                if Task.isCancelled || !isActive {
                    transcriber.stop()
                } else {
                    self.transcriber = transcriber
                    live = .running
                }
            } catch {
                if !Task.isCancelled { live = .failed(error.localizedDescription) }
            }
            if !Task.isCancelled { liveTask = nil }
        }
    }

    private func stopLive(_ next: LiveState) {
        liveTask?.cancel()
        liveTask = nil
        transcriber?.stop()
        transcriber = nil
        live = next
        keepPending(until: time)
    }

    /// まだ変わるはずだった文も残す
    private func keepPending(until end: Double) {
        guard !pending.isEmpty else { return }
        utterances.append(Utterance(start: utterances.last?.end ?? 0, end: end, speaker: speaker, text: pending))
        pending = ""
    }

    private func add(_ piece: SpeechEngine.Piece) {
        guard let lesson else { return }
        if piece.isFinal {
            let text = correct(piece.text)
            utterances.append(Utterance(start: piece.start, end: piece.end, speaker: lesson.speaker(at: piece.start), text: text))
            pending = ""
            // 落ちても文字が残るように、確定するたびに保存する
            try? store.save(Transcript(utterances: utterances), for: lesson.id)
        } else {
            pending = correct(piece.text)
        }
    }

    // MARK: 端末の状態

    private func observe() {
        func on(_ name: Notification.Name, _ object: Any? = nil, _ action: @escaping @MainActor (Recorder, Notification) -> Void) {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    if let self { action(self, note) }
                }
            })
        }
        on(AVAudioSession.interruptionNotification) { $0.interrupted($1) }
        on(.AVAudioEngineConfigurationChange) { recorder, note in
            // マイクが変わるとエンジンが止まるので、つなぎ直す
            guard recorder.state == .recording, let engine = recorder.capture?.engine,
                  note.object as? AVAudioEngine === engine, !engine.isRunning else { return }
            recorder.capture?.stop()
            recorder.state = .interrupted
            recorder.resume()
        }
        on(AVAudioSession.mediaServicesWereResetNotification) { recorder, _ in
            guard recorder.state != .paused else { return }
            recorder.capture?.rebuild()
            recorder.state = .interrupted
            recorder.resume()
        }
        for name in PowerState.changes { on(name) { recorder, _ in recorder.powerChanged() } }
    }

    private func interrupted(_ note: Notification) {
        guard let value = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
        switch AVAudioSession.InterruptionType(rawValue: value) {
        case .began where state == .recording:
            capture?.stop()
            state = .interrupted
            level = 0
            problem = "通話などのため、録音が止まっています。"
        case .ended where state == .interrupted:
            resume()
        default:
            break
        }
    }

    /// 画面を暗くしている間は、電池のために録音だけを続ける。文字は、授業の後の文字起こしで揃う。
    func setDimmed(_ isDimmed: Bool) {
        self.isDimmed = isDimmed
        guard isActive else { return }
        level = 0
        powerChanged()
    }

    private var savesPower: Bool { isDimmed || PowerState.shouldSave }

    private func powerChanged() {
        if savesPower {
            if live == .running || live == .starting { stopLive(.savingPower) }
        } else if live == .savingPower {
            startLive()
        }
    }
}

/// 電池と温度。余裕がない時は録音だけを続ける。
@MainActor
enum PowerState {
    static var shouldSave: Bool { isLow || isHot }

    static var isCharging: Bool { battery == .charging || battery == .full }

    private static var isLow: Bool {
        guard battery == .unplugged else { return false }
        return ProcessInfo.processInfo.isLowPowerModeEnabled || (0..<0.2).contains(UIDevice.current.batteryLevel)
    }

    private static var isHot: Bool {
        ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical
    }

    private static var battery: UIDevice.BatteryState {
        UIDevice.current.isBatteryMonitoringEnabled = true
        return UIDevice.current.batteryState
    }

    /// これらが届いた時は、上の値が変わっているかもしれない
    static let changes: [Notification.Name] = [
        UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification,
        ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange,
    ]
}
