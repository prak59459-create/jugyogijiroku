import SwiftUI

/// 議事録を書いている間の絵。4 行を順に書き、書き終わると新しい紙に替わる。
public struct LookWriting: View {
    @State private var time = 0.0

    public init() {}

    public var body: some View {
        if ArtBook.has(Look.shared.design.rawValue, "writing") { stage } else { LookSpinner() }
    }

    private var stage: some View {
        let moves = Look.shared.moves
        return ArtView("writing", inputs: LookWriting.pose(at: time))
            .accessibilityHidden(true)
            .task(id: moves) {
                guard moves else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    time += 0.1
                }
            }
    }

    /// 1 行を書く時間と、次の行へ移る時間（秒）
    private static let line = 1.7, jump = 0.4
    /// 書き終わってから、新しい紙に替わるまでの時間
    private static let rest = 1.4

    /// 絵に渡す値。row0 から row3 は書いた所まで、penX と penY はペン先の場所。
    static func pose(at time: Double) -> [String: Double] {
        let step = line + jump, whole = step * 4 + rest, now = time.truncatingRemainder(dividingBy: whole)
        var pose: [String: Double] = [:]
        for row in 0..<4 { pose["row\(row)"] = min(max((now - step * Double(row)) / line, 0), 1) }
        let row = min(Int(now / step), 3), part = now - step * Double(row)
        if part <= line || row == 3 {
            pose["penX"] = min(part / line, 1)
            pose["penY"] = Double(row) / 3
        } else {
            // 行の終わりから、次の行の初めへ戻る
            let back = (part - line) / jump
            pose["penX"] = 1 - back
            pose["penY"] = (Double(row) + back) / 3
        }
        return pose
    }
}
