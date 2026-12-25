import Foundation

/// 生成を止めたり、待たせたりする。iPadOS は裏にいるアプリの GPU 利用を認めないので、裏に回る間は待たせる。
public final class GenerationControl: @unchecked Sendable {
    public init() {}

    private let condition = NSCondition()
    private var paused = false
    private var pauseCount = 0
    private var cancelled = false

    public func setPaused(_ value: Bool) {
        condition.withLock {
            if value, !paused { pauseCount += 1 }
            paused = value
            condition.broadcast()
        }
    }

    /// これまでに待たせた回数。計算の前と後で違えば、その間に裏へ回っている。
    var pauses: Int { condition.withLock { pauseCount } }

    public func cancel() {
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

public enum GenerationProgress: Sendable, Equatable {
    case loading
    /// 文字起こしを読んでいる割合
    case reading(Double)
    /// これまでに考えたことと、考えている割合（上限に対する。分からない時は nil）
    case thinking(String, Double?)
    /// これまでに書いた議事録
    case writing(String)
    /// 外の AI にまた送れるようになるのを待っている。残りの秒数。
    case waiting(Int)

    public var label: String {
        switch self {
        case .loading: "モデルを準備しています"
        case .reading(let ratio): "文字起こしを読んでいます \(Int(ratio * 100))%"
        case .thinking: "内容を考えています"
        case .writing: "議事録を書いています"
        case .waiting(let seconds): "また送れるようになるまで待っています（あと\(seconds)秒）"
        }
    }

    /// 名前を戻す時などに、文章を置き換える
    public func map(_ change: (String) -> String) -> GenerationProgress {
        switch self {
        case .thinking(let text, let ratio): .thinking(change(text), ratio)
        case .writing(let text): .writing(change(text))
        case .loading, .reading, .waiting: self
        }
    }

    /// 時間を測る時の段階。待っている時間は、前の段階に入れる。
    public var stage: DeviceRecord.Stage? {
        switch self {
        case .loading: .loading
        case .reading: .reading
        case .thinking: .thinking
        case .writing: .writing
        case .waiting: nil
        }
    }

    public var ratio: Double? {
        switch self {
        case .loading, .writing, .waiting: nil
        case .reading(let ratio): ratio
        case .thinking(_, let ratio): ratio
        }
    }
}
