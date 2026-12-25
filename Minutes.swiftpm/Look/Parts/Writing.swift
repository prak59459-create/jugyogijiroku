import MinutesArt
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
    /// 4 行を書き終わってから、また書き始めるまでの時間
    private static let rest = 1.9

    /// 絵に渡す値。
    /// row0 から row3 は書いた所まで、penX と penY はペン先の場所、pen は書いている間だけ 1。
    /// 書き終わった後は、wiping が 1 になり、wipe が 0 から 1 へ進む。wipeX と wipeY は、消す物の場所。
    static func pose(at time: Double) -> [String: Double] {
        let step = line + jump, written = step * 4 - jump, now = time.truncatingRemainder(dividingBy: written + rest)
        return now < written ? writing(now, step) : clearing(now - written)
    }

    private static func writing(_ now: Double, _ step: Double) -> [String: Double] {
        var pose: [String: Double] = ["pen": 1, "wipe": 0, "wiping": 0]
        for row in 0..<4 { pose["row\(row)"] = min(max((now - step * Double(row)) / line, 0), 1) }
        let row = min(Int(now / step), 3), part = now - step * Double(row)
        if part <= line {
            pose["penX"] = part / line
            pose["penY"] = Double(row) / 3
        } else {
            // 行の終わりから、次の行の初めへ戻る
            let back = (part - line) / jump
            pose["penX"] = 1 - back
            pose["penY"] = (Double(row) + back) / 3
        }
        return pose
    }

    /// 左から右、右から左、左から右と拭く。長さは、絵の中の道のり。
    private static func clearing(_ now: Double) -> [String: Double] {
        let wipe = min(max((now - 0.2) / 1.35, 0), 1), across = 480.0, down = 105.0, far = wipe * (across * 3 + down * 2)
        let x: Double, y: Double
        if far < across {
            (x, y) = (far / across, 0)
        } else if far < across + down {
            (x, y) = (1, (far - across) / down / 2)
        } else if far < across * 2 + down {
            (x, y) = (1 - (far - across - down) / across, 0.5)
        } else if far < across * 2 + down * 2 {
            (x, y) = (0, 0.5 + (far - across * 2 - down) / down / 2)
        } else {
            (x, y) = ((far - across * 2 - down * 2) / across, 1)
        }
        // 拭き終わったら、見えないうちに字を消しておく
        let ink: Double = now < 1.6 ? 1 : 0
        return [
            "row0": ink, "row1": ink, "row2": ink, "row3": ink, "pen": 0, "penX": 0, "penY": 0,
            "wipe": wipe, "wiping": now > 0.1 && now < 1.6 ? 1 : 0, "wipeX": x, "wipeY": y,
        ]
    }
}
