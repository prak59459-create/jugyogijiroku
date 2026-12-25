import CoreGraphics
import SwiftUI

/// 同じ番号なら、いつも同じ目が出るさいころ
public struct Dice: Sendable {
    private var state: Int

    public init(_ seed: Int) { state = (seed * 7919 + 104_729) % 2_147_483_647 }

    /// 0 から 1
    public mutating func roll() -> Double {
        state = (state * 16807) % 2_147_483_647
        return Double(state) / 2_147_483_647
    }

    /// -size から size
    public mutating func shake(_ size: Double) -> Double { (roll() * 2 - 1) * size }
}

/// 手で引いたような線。design/rough.js と同じ計算。
public enum Rough {
    /// まっすぐな線。少しだけたわむ。
    public static func line(_ from: CGPoint, _ to: CGPoint, _ seed: Int) -> Path {
        var dice = Dice(seed)
        let dx = Double(to.x - from.x), dy = Double(to.y - from.y), length = max(hypot(dx, dy), 1)
        let nx = -dy / length, ny = dx / length, bow = min(2.4, length * 0.006)
        let at = 0.3 + dice.roll() * 0.15, first = dice.shake(bow), second = dice.shake(bow)
        func near(_ point: CGPoint) -> CGPoint { CGPoint(x: Double(point.x) + dice.shake(0.8), y: Double(point.y) + dice.shake(0.8)) }
        func part(_ ratio: Double, _ push: Double) -> CGPoint {
            CGPoint(x: Double(from.x) + dx * ratio + nx * push, y: Double(from.y) + dy * ratio + ny * push)
        }
        var path = Path()
        path.move(to: near(from))
        path.addCurve(to: near(to), control1: part(at, first), control2: part(1 - at, second))
        return path
    }

    /// 四角。1 辺ずつ、角を少し行きすぎて引く。
    public static func box(_ rect: CGRect, _ seed: Int, over: Double = 3) -> [Path] {
        var dice = Dice(seed)
        func side(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> Path {
            let dx = x1 - x0, dy = y1 - y0, length = max(hypot(dx, dy), 1), ux = dx / length, uy = dy / length
            let before = over * (0.4 + dice.roll() * 0.8), after = over * (0.4 + dice.roll() * 0.8)
            let bow = dice.shake(min(2.2, length * 0.012)), middle = 0.35 + dice.roll() * 0.3
            let start = CGPoint(x: x0 - ux * before + dice.shake(0.9), y: y0 - uy * before + dice.shake(0.9))
            let end = CGPoint(x: x1 + ux * after + dice.shake(0.9), y: y1 + uy * after + dice.shake(0.9))
            var path = Path()
            path.move(to: start)
            path.addQuadCurve(to: end, control: CGPoint(x: x0 + dx * middle - uy * bow, y: y0 + dy * middle + ux * bow))
            return path
        }
        let left = Double(rect.minX), top = Double(rect.minY), right = Double(rect.maxX), bottom = Double(rect.maxY)
        return [side(left, top, right, top), side(right, top, right, bottom), side(left, top, left, bottom), side(left, bottom, right, bottom)]
    }

    /// 丸で囲む線。1 周と少し。横に長い時は、角の丸い四角に近づける。
    public static func loop(_ rect: CGRect, _ seed: Int) -> Path {
        var dice = Dice(seed)
        let w = Double(rect.width), h = Double(rect.height), cx = w / 2, cy = h / 2, count = 16
        let start = -2.45 + dice.roll() * 0.25, power = 2 / min(2 + max(w / max(h, 1), h / max(w, 1)) * 0.42, 5.5)
        func bend(_ value: Double) -> Double { (value < 0 ? -1 : 1) * pow(abs(value), power) }
        var points: [CGPoint] = []
        for index in 0...(count + 1) {
            let angle = start + Double(index) / Double(count) * .pi * 2, drift = (Double(index) - Double(count) / 2) * 0.16
            let x = cx + bend(cos(angle)) * (cx + drift) + (dice.roll() - 0.5) * 2.2
            let y = cy + bend(sin(angle)) * (cy + drift) + (dice.roll() - 0.5) * 2.2
            points.append(CGPoint(x: Double(rect.minX) + x, y: Double(rect.minY) + y))
        }
        return smooth(points)
    }

    /// 点を通る、なめらかな線
    static func smooth(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        func gap(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(Double(a.x - b.x), Double(a.y - b.y)) }
        for index in 0..<(points.count - 1) {
            let before = index > 0 ? points[index - 1] : points[index], from = points[index], to = points[index + 1]
            let after = index + 2 < points.count ? points[index + 2] : to
            // 点の間が短い所で、線が行きすぎて輪にならないようにする
            let ratio = min(1, gap(from, to) / max(gap(before, to), gap(from, after), 1)) / 2.6
            let first = CGPoint(x: Double(from.x) + Double(to.x - before.x) * ratio, y: Double(from.y) + Double(to.y - before.y) * ratio)
            let second = CGPoint(x: Double(to.x) - Double(after.x - from.x) * ratio, y: Double(to.y) - Double(after.y - from.y) * ratio)
            path.addCurve(to: to, control1: first, control2: second)
        }
        return path
    }
}
