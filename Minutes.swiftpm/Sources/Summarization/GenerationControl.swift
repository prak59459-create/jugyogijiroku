import Foundation

/// 生成を止めたり、待たせたりする。iPadOS は裏にいるアプリの GPU 利用を認めないので、裏に回る間は待たせる。
final class GenerationControl: @unchecked Sendable {
    private let condition = NSCondition()
    private var paused = false
    private var pauseCount = 0
    private var cancelled = false

    func setPaused(_ value: Bool) {
        condition.withLock {
            if value, !paused { pauseCount += 1 }
            paused = value
            condition.broadcast()
        }
    }

    /// これまでに待たせた回数。計算の前と後で違えば、その間に裏へ回っている。
    var pauses: Int { condition.withLock { pauseCount } }

    func cancel() {
        condition.withLock {
            cancelled = true
            condition.broadcast()
        }
    }

    /// 1トークンごとに呼ぶ。待つ必要があれば、ここで待つ。
    func checkpoint() throws {
        try condition.withLock {
            while paused && !cancelled { condition.wait() }
            if cancelled { throw CancellationError() }
        }
    }
}

enum GenerationProgress: Sendable, Equatable {
    case loading
    /// 文字起こしを読んでいる割合
    case reading(Double)
    /// 考えている割合（上限に対する）
    case thinking(Double)
    /// 書いた文字数
    case writing(Int)

    var label: String {
        switch self {
        case .loading: "モデルを準備しています"
        case .reading(let ratio): "文字起こしを読んでいます \(Int(ratio * 100))%"
        case .thinking: "内容を考えています"
        case .writing(let count): "議事録を書いています（\(count)字）"
        }
    }
}
