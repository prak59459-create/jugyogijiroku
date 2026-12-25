import Foundation
import MinutesCore
import Observation

/// 時間割の授業が始まる時刻に、録音するかを聞くか、自動で録音を始める。アプリを開いている間だけ働く。
@MainActor @Observable
public final class Bell {
    public enum Mode: String, Codable, CaseIterable, Identifiable {
        case off, ask, auto
        public var id: String { rawValue }

        public var label: String {
            switch self {
            case .off: "何もしない"
            case .ask: "録音するかを聞く"
            case .auto: "自動で録音を始める"
            }
        }
    }

    /// 録音するかを聞いている授業
    public private(set) var asking: Timetable.Slot?
    /// 自動で録音を始めるために、画面を消さずに待っている授業
    public private(set) var waiting: Timetable.Slot?

    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private var timer: Timer?
    /// 「録音しない」を選んだか、もう始めようとした授業
    @ObservationIgnored private var done: Set<String> = []

    init(model: AppModel) { self.model = model }

    /// アプリが前面にある間だけ、時刻を見る
    public func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        check()
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 今回は録音しない
    public func skip() {
        if let slot = asking ?? waiting { done.insert(key(slot, Date())) }
        check()
    }

    public func accept() {
        guard let slot = asking else { return }
        begin(slot, Date())
    }

    public func check(now: Date = Date()) {
        let mode = model.settings.bell, timetable = model.settings.timetable, isBusy = model.recorder.isActive || model.resumable != nil
        var found = mode == .off || isBusy ? nil : timetable.starting(at: now)
        if let slot = found, done.contains(key(slot, now)) || isRecorded(slot, now) { found = nil }
        var next = mode == .auto && !isBusy && found == nil ? timetable.next(from: now, within: 60) : nil
        if let slot = next, done.contains(key(slot, now)) { next = nil }
        if next != waiting {
            waiting = next
            KeepAwake.set(.waiting, next != nil)
        }
        if mode == .auto, let slot = found { return begin(slot, now) }
        if found != asking { asking = found }
    }

    private func begin(_ slot: Timetable.Slot, _ now: Date) {
        // うまく始まらなかった時に、何度も始めようとしない
        done.insert(key(slot, now))
        asking = nil
        model.record(subject: slot.subject, period: slot.period.number)
    }

    private func key(_ slot: Timetable.Slot, _ now: Date) -> String { "\(Day(now)) \(slot.id)" }

    private func isRecorded(_ slot: Timetable.Slot, _ now: Date) -> Bool {
        let today = Day(now)
        return model.lessons.lessons.values.contains { $0.date == today && $0.period == slot.id }
    }
}
