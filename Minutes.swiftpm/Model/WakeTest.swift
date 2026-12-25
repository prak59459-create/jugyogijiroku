import Foundation
import MinutesCore
import Observation

/// 触らずに置いた iPad の画面が、自動ロックの時間が過ぎても消えないかを、授業の前に試す。
/// 消えた時は、消さないためのやり方を 1 つ増やして、もう一度試せるようにする。
@MainActor @Observable
public final class WakeTest {
    public enum State: Equatable {
        case idle
        /// 始めた時刻と、試す秒数
        case running(Date, TimeInterval)
        /// 最後まで消えなかった。試した秒数。
        case passed(TimeInterval)
        /// 途中で消えた。消えるまでの秒数。
        case failed(TimeInterval)
        /// 途中で触ったか、ほかのアプリに移った
        case stopped
    }

    public private(set) var state = State.idle
    @ObservationIgnored private var timer: Task<Void, Never>?

    var isRunning: Bool {
        if case .running = state { true } else { false }
    }

    public func start(minutes: Int) {
        let length = TimeInterval(minutes * 60)
        state = .running(Date(), length)
        KeepAwake.set(.trial, true)
        timer = Task {
            try? await Task.sleep(for: .seconds(length))
            if !Task.isCancelled { finish(.passed(length)) }
        }
    }

    public func stop() { if isRunning { finish(.stopped) } }

    /// アプリが前面でなくなった時に呼ぶ。idle は、最後に触ってからの秒数。
    public func left(idle: TimeInterval) {
        guard case .running(let start, _) = state else { return }
        let seconds = Date().timeIntervalSince(start)
        // 触らないまま消えたなら、自動ロックか、電源ボタン
        finish(min(idle, seconds) > 20 ? .failed(seconds) : .stopped)
        if case .failed = state { KeepAwake.strengthen() }
    }

    private func finish(_ next: State) {
        timer?.cancel()
        timer = nil
        state = next
        KeepAwake.set(.trial, false)
        switch next {
        case .passed(let seconds):
            UserDefaults.standard.set(Int(seconds / 60), forKey: WakeTest.key)
            Journal.write("画面の試験: \(Int(seconds / 60))分、消えなかった（やり方 \(KeepAwake.level)）")
        case .failed(let seconds): Journal.write("画面の試験: \(Int(seconds))秒で消えた（やり方 \(KeepAwake.level)）")
        case .idle, .running, .stopped: break
        }
    }

    private static let key = "awakeMinutes"

    /// これまでに、消えないことを確かめた分
    public static var confirmed: Int { UserDefaults.standard.integer(forKey: key) }
}
