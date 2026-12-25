import AVFoundation
import MinutesCore
import MinutesEngine
import MinutesTyping
import Observation
import UIKit

/// 授業1回分の録音。録音を最優先にし、文字起こしなどの失敗では止めない。
@MainActor @Observable
public final class Recorder {
    public enum State {
        case idle, recording, paused
        /// 通話などで止められた
        case interrupted

        public var label: String {
            switch self {
            case .idle: ""
            case .recording: "録音中"
            case .paused: "一時停止中"
            case .interrupted: "録音が止まっています"
            }
        }
    }

    public enum LiveState: Equatable {
        case off, starting, running
        case savingPower
        case failed(String)
    }

    /// 録音のしかた
    public struct Options {
        /// 録音中にも文字にする
        var transcribes = true
        /// 授業が終わったようなら、声がするまで書くのを休む
        var rests = true
        /// 時間割の授業の終わり。時間割にない録音では nil。
        var classEnd: Date?
        /// 文字起こしの手がかりにする語
        public var words: [String] = []
        /// 聞き間違いを直す
        public var correct: (String) -> String = { $0 }
    }

    public private(set) var state = State.idle
    /// 静かになったので、書くのを休んでいる。声がしたら、その少し前から続ける。
    public private(set) var isResting = false
    public private(set) var lesson: Lesson?
    /// 画面に出す長さ。電池のため、秒が変わった時だけ書き換える。
    public private(set) var seconds = 0.0
    public private(set) var level: Float = 0
    /// 録音中の文字起こしで確定した分と、まだ変わる分
    public private(set) var utterances: [Utterance] = []
    public private(set) var pending = ""
    public private(set) var live = LiveState.off
    public private(set) var problem: String?
    /// 声が小さい時などの知らせ。授業が終わってから気付くのでは遅いので、録音中に出す。
    public private(set) var warning: String?
    /// つながっているマイクと、使っているマイク
    public private(set) var microphones: [Microphone] = []
    public private(set) var microphone: Microphone?

    /// 録音が終わった時に呼ぶ
    @ObservationIgnored var onFinish: (Lesson) -> Void = { _ in }

    @ObservationIgnored private let store: LessonStore
    @ObservationIgnored private var capture: AudioCapture?
    @ObservationIgnored private var transcriber: LiveTranscriber?
    @ObservationIgnored private var liveTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// 再開できなかった時に、後でもう一度試す
    @ObservationIgnored private var retry: Task<Void, Never>?
    /// 録音した長さ
    @ObservationIgnored private var time = 0.0 {
        didSet { if Int(time) != Int(seconds) { seconds = time } }
    }
    /// 画面を暗くしている
    @ObservationIgnored private var isDimmed = false
    /// 録音したままアプリを離れた時刻
    @ObservationIgnored private var leftAt: Date?
    @ObservationIgnored private var wasLocked = false
    @ObservationIgnored private var options = Options()
    @ObservationIgnored private var meter = VoiceMeter()
    /// 今回、録り始めた所。途中からの録音では、前の録音の終わり。
    @ObservationIgnored private var origin = 0.0

    init(store: LessonStore) {
        self.store = store
    }

    public var isActive: Bool { state != .idle }
    /// 録り始めたばかり
    var isEarly: Bool { time - origin < 180 }
    /// 画面に出す今の状態
    public var label: String { isResting ? "静かなので休んでいます" : state.label }
    public var speaker: Speaker { lesson?.speakerChanges.last?.speaker ?? .teacher }

    // MARK: 操作

    /// 録音を始める。途中で終わった録音なら、続きから書き足す。
    public func start(_ lesson: Lesson, options: Options) async throws {
        guard state == .idle else { throw RecorderError.busy }
        guard await AVAudioApplication.requestRecordPermission() else { throw RecorderError.denied }
        guard state == .idle else { throw RecorderError.busy }
        guard Storage.free > 300_000_000 else { throw RecorderError.noSpace }

        let isNew = store.lessons[lesson.id] == nil
        try store.save(lesson)
        guard let url = store.recordingURL(lesson.id) else { throw CocoaError(.fileNoSuchFile) }
        do {
            try Microphone.activate()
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
        self.options = options
        origin = time
        meter = VoiceMeter()
        utterances = store.transcript(lesson.id)?.utterances ?? []
        pending = ""
        problem = nil
        state = .recording
        updateMicrophones()
        KeepAwake.set(.recording, true)
        observe()
        live = .off
        if options.transcribes { startLive() }
    }

    public func pause() { halt(.paused) }

    /// マイクを止める
    private func halt(_ next: State) {
        guard state == .recording else { return }
        capture?.stop()
        if isResting { wake(writesKept: false) }
        state = next
        level = 0
        warning = nil
    }

    public func resume() {
        retry?.cancel()
        retry = nil
        guard state == .paused || state == .interrupted else { return }
        do {
            try Microphone.activate()
            try capture?.start()
            state = .recording
            meter.restart()
            updateMicrophones()
            problem = leftAt.map { gap(since: $0) }
            leftAt = nil
        } catch {
            state = .interrupted
            problem = "録音を再開できません。\(error.localizedDescription)"
            // アプリに戻った直後や通話の直後は、まだマイクを使えないことがある。使えるようになるまで、時々試す。
            retry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled, UIApplication.shared.applicationState == .active { self?.resume() }
            }
        }
    }

    public func mark(_ kind: Mark.Kind = .important) {
        change { $0.marks.append(Mark(time, kind)) }
    }

    /// 間違えて付けた時に、その種類の最後の印を消す
    public func unmark(_ kind: Mark.Kind) {
        change { lesson in
            if let index = lesson.marks.lastIndex(where: { $0.kind == kind }) { lesson.marks.remove(at: index) }
        }
    }

    public func count(of kind: Mark.Kind) -> Int { lesson?.marks.filter { $0.kind == kind }.count ?? 0 }

    /// 使うマイクを変える。次の録音でも、つながっていればそのマイクを使う。
    public func use(_ microphone: Microphone) {
        Microphone.chosen = microphone.id
        Microphone.choose()
        updateMicrophones()
    }

    private func updateMicrophones() {
        microphones = Microphone.all
        microphone = Microphone.current
    }

    public func setSpeaker(_ speaker: Speaker) {
        guard speaker != self.speaker else { return }
        change { $0.speakerChanges.append(.init(time: time, speaker: speaker)) }
    }

    public func stop() {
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

        retry?.cancel()
        retry = nil
        stopLive(.off)
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        KeepAwake.set(.recording, false)
        self.capture = nil
        self.lesson = nil
        leftAt = nil
        state = .idle
        isResting = false
        warning = nil
        time = 0
        level = 0
        utterances = []
        pending = ""
        Microphone.deactivate()
        onFinish(lesson)
    }

    /// Swift Playground のアプリは、裏にいる間マイクを使えない。止めておき、戻った時に続きから録る。
    /// idle は、最後に画面に触ってからの秒数。
    func enteredBackground(idle: TimeInterval) {
        guard state == .recording else { return }
        halt(.interrupted)
        leftAt = Date()
        // 触らないまま、自動ロックで選べる時間（2、5、10、15分）がちょうど過ぎていれば、自動ロックで消えている
        let limits: [TimeInterval] = [120, 300, 600, 900]
        wasLocked = limits.contains { abs(idle - $0) < 15 }
        // 次からは、画面を消さないためのやり方を増やす
        if wasLocked { KeepAwake.strengthen() }
    }

    /// アプリが前面に戻った時に呼ぶ
    func becameActive() {
        stopIfOver()
        if state == .interrupted { resume() }
    }

    private func gap(since time: Date) -> String {
        let length = Clock.text(Date().timeIntervalSince(time))
        return wasLocked
            ? "自動ロックで画面が消え、\(length) の間は録音できていません。iPad の 設定 > 画面表示と明るさ > 自動ロック を「なし」にするか、ボイスメモで録ってください。"
            : "アプリを離れていた \(length) の間は、録音できていません。"
    }

    // MARK: 録音中

    private func receive(_ chunk: AudioCapture.Chunk) {
        guard isActive else { return }
        if chunk.isWritten {
            time = chunk.end
            transcriber?.feed(chunk.buffer, start: chunk.start)
        }
        if chunk.isNew, state == .recording {
            if !isDimmed { level = chunk.level }
            listen(chunk)
        }
        stopIfOver()
    }

    /// 声が入っているかを調べる
    private func listen(_ chunk: AudioCapture.Chunk) {
        meter.add(chunk.decibels, length: chunk.length, end: time)
        if isResting {
            // 物音では続けないように、続けて声がしてから
            if meter.recent > 1 { wake(writesKept: true) }
            return
        }
        let new = meter.hearing.warning(isEarly: isEarly)
        if new != warning { warning = new }
        let lastVoice = [meter.lastVoice, utterances.last?.end].compactMap { $0 }.max()
        if options.rests,
           EarlyEnd.isOver(time: time, lastVoice: lastVoice, spoken: meter.spoken, remaining: options.classEnd?.timeIntervalSinceNow) { rest() }
    }

    private func rest() {
        isResting = true
        warning = nil
        capture?.rest()
        Journal.write("静かなので録音を休む")
    }

    private func wake(writesKept: Bool) {
        isResting = false
        capture?.wake(writesKept: writesKept)
        Journal.write("録音の続きを書く")
    }

    private func stopIfOver() {
        if let end = lesson?.autoStopAt, Date() >= end { stop() }
    }

    private func fail(_ error: Error) {
        guard state == .recording else { return }
        halt(.interrupted)
        problem = "録音を書き込めません。\(error.localizedDescription)"
    }

    private func change(_ edit: (inout Lesson) -> Void) {
        guard var lesson else { return }
        edit(&lesson)
        self.lesson = lesson
        do { try store.save(lesson) } catch { problem = error.localizedDescription }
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
                try await transcriber.start(words: options.words) { [weak self] piece in self?.add(piece) } onFailure: { [weak self] error in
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
            let text = options.correct(piece.text)
            utterances.append(Utterance(start: piece.start, end: piece.end, speaker: lesson.speaker(at: piece.start), text: text))
            pending = ""
            // 落ちても文字が残るように、確定するたびに保存する
            try? store.save(Transcript(utterances: utterances), for: lesson.id)
        } else {
            pending = options.correct(piece.text)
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
            guard let engine = recorder.capture?.engine, note.object as? AVAudioEngine === engine else { return }
            // 知らせを受け取っている間にエンジンを捨てると、固まることがある
            Task { recorder.reconnect() }
        }
        on(AVAudioSession.routeChangeNotification) { recorder, note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap { AVAudioSession.RouteChangeReason(rawValue: $0) }
            // 選んだマイクがつながった時と、使っていたマイクがなくなった時
            if reason == .newDeviceAvailable || reason == .oldDeviceUnavailable { Microphone.choose() }
            recorder.updateMicrophones()
        }
        on(AVAudioSession.mediaServicesWereResetNotification) { recorder, _ in
            guard recorder.state != .paused else { return }
            recorder.state = .interrupted
            recorder.resume()
        }
        for name in PowerState.changes { on(name) { recorder, _ in recorder.powerChanged() } }
    }

    /// マイクが変わるとエンジンが止まるので、つなぎ直す
    private func reconnect() {
        guard state == .recording, capture?.engine?.isRunning != true else { return }
        halt(.interrupted)
        resume()
    }

    private func interrupted(_ note: Notification) {
        guard let value = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
        switch AVAudioSession.InterruptionType(rawValue: value) {
        case .began where state == .recording:
            halt(.interrupted)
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
