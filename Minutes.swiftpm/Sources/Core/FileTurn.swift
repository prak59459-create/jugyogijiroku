import Foundation

/// 「ファイル」や iCloud、ほかのアプリと順番にファイルを使う時の、1 回分の順番。
/// NSFileCoordinator で順番が来るまで止まって待つと、相手が固まっている時に、cancel しても戻らないことがある。
/// 別の列で順番を待たせておき、待つ時間の上限を必ず守る。
final class FileTurn: @unchecked Sendable {
    private enum State {
        case waiting
        /// 自分の番
        case mine
        case failed(any Error)
        /// 使い終わったか、待つのをやめた
        case over
    }

    private static let queue = OperationQueue()

    private let coordinator = NSFileCoordinator()
    /// 使うファイル。待つ間に名前が変わると、新しい場所になる。
    private let intent: NSFileAccessIntent
    private let condition = NSCondition()
    private var state = State.waiting

    init(_ file: URL, writes: Bool) {
        intent = writes ? .writingIntent(with: file, options: .forReplacing) : .readingIntent(with: file, options: [])
        coordinator.coordinate(with: [intent], queue: FileTurn.queue) { error in self.come(error) }
    }

    /// 順番が来たら、使い終わるまで返さない。返すと、次の相手の番になる。
    private func come(_ error: (any Error)?) {
        condition.withLock {
            guard case .waiting = state else { return }
            if let error { state = .failed(error) } else { state = .mine }
            condition.broadcast()
            while case .mine = state { condition.wait() }
        }
    }

    /// 自分の番になったら、使うファイルの場所を返す。patience 秒たっても来なければ nil。patience が nil なら、来るまで待つ。
    func wait(_ patience: Double?) throws -> URL? {
        let limit = patience.map { Date(timeIntervalSinceNow: $0) }
        let isMine = try condition.withLock { () -> Bool in
            while case .waiting = state {
                guard let limit else {
                    condition.wait()
                    continue
                }
                if !condition.wait(until: limit) { break }
            }
            switch state {
            case .mine: return true
            case .failed(let error): throw error
            case .waiting, .over:
                state = .over
                return false
            }
        }
        if !isMine { coordinator.cancel() }
        return isMine ? intent.url : nil
    }

    /// 使い終わった。待つのをやめた後に呼んでもよい。
    func finish() {
        condition.withLock {
            state = .over
            condition.broadcast()
        }
    }
}

extension URL {
    /// iCloud に置いたファイルやフォルダ
    var isInCloud: Bool { (try? resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true }
}
