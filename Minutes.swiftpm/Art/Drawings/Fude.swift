import CoreGraphics
import SwiftUI

/// なめらかな、でたらめ。0 のまわりを、-1 から 1 で動く。every は、山から山までのだいたいの長さ。
struct Wobble {
    private let values: [Double]
    private let every: Double

    init(_ seed: Int, every: Double = 1) {
        var dice = Dice(seed), values: [Double] = []
        for _ in 0..<64 { values.append(dice.roll() * 2 - 1) }
        self.values = values
        self.every = every
    }

    func at(_ place: Double) -> Double {
        let turn = place / every, low = turn.rounded(.down), rest = turn - low, soft = rest * rest * (3 - 2 * rest)
        let index = ((Int(low) % 64) + 64) % 64
        return values[index] * (1 - soft) + values[(index + 1) % 64] * soft
    }
}

/// 筆の力の入れ方。線の上の場所（0 から 1）と、太さの割合。
public struct Press: Sendable {
    var at: Double
    var wide: Double

    public init(_ at: Double, _ wide: Double) {
        self.at = at
        self.wide = wide
    }
}

/// 毛筆の線を、墨の形にする。design/brush.js と同じ考え方。同じ番号なら、いつも同じ形になる。
public enum Fude {
    /// 点の輪を、角のない閉じた形にする
    static func ring(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard points.count > 2, let first = points.first, let last = points.last else { return path }
        path.move(to: middle(last, first))
        for (index, point) in points.enumerated() {
            path.addQuadCurve(to: middle(point, points[(index + 1) % points.count]), control: point)
        }
        path.closeSubpath()
        return path
    }

    private static func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

    /// 線の上の場所での、太さの割合
    static func wide(_ press: [Press], _ place: Double) -> Double {
        guard let first = press.first else { return 1 }
        var from = first
        for next in press.dropFirst() {
            if place <= next.at {
                let ratio = min(max((place - from.at) / max(next.at - from.at, 0.0001), 0), 1), soft = ratio * ratio * (3 - 2 * ratio)
                return from.wide + (next.wide - from.wide) * soft
            }
            from = next
        }
        return from.wide
    }

    /// 筆の線 1 本。place は、0 から 1 の所の点。rag は、ふちのゆらぎ。gap は、形を作る点の間。
    static func stroke(_ place: (Double) -> CGPoint, length: Double, width: Double, _ press: [Press], seed: Int, rag: Double = 0.1, gap: Double = 10) -> Path {
        let count = max(4, Int(length / gap)), one = Wobble(seed, every: 1.7), two = Wobble(seed + 31, every: 1.3)
        var left: [CGPoint] = [], right: [CGPoint] = []
        for index in 0...count {
            let t = Double(index) / Double(count), here = place(t), before = place(max(t - 0.012, 0)), after = place(min(t + 0.012, 1))
            let dx = Double(after.x - before.x), dy = Double(after.y - before.y), size = max(hypot(dx, dy), 0.0001), ux = dx / size, uy = dy / size
            let half = max(width * wide(press, t) / 2, 0.12), isEnd = index == 0 || index == count
            // 入りは左上から、終わりは右下へ、斜めにふれる
            let slant: Double = index == 0 ? half * 0.25 : index == count ? half * 0.18 : 0
            let near = isEnd ? half : half * (1 + rag * one.at(Double(index))), far = isEnd ? half : half * (1 + rag * two.at(Double(index)))
            let x = Double(here.x), y = Double(here.y)
            if index == 0 { left.append(CGPoint(x: x - ux * half * 0.55, y: y - uy * half * 0.55)) }
            left.append(CGPoint(x: x - uy * near + ux * slant, y: y + ux * near + uy * slant))
            right.append(CGPoint(x: x + uy * far - ux * slant, y: y - ux * far - uy * slant))
            if index == count { left.append(CGPoint(x: x + ux * half * 0.55, y: y + uy * half * 0.55)) }
        }
        return ring(left + right.reversed())
    }

    /// まっすぐな線。bow は、まん中のふくらみ。
    public static func line(_ from: CGPoint, _ to: CGPoint, width: Double, _ press: [Press], bow: Double = 0, seed: Int, rag: Double = 0.1, gap: Double = 10) -> Path {
        let dx = Double(to.x - from.x), dy = Double(to.y - from.y), length = max(hypot(dx, dy), 1), nx = -dy / length, ny = dx / length
        func place(_ t: Double) -> CGPoint {
            let push = sin(t * .pi) * bow
            return CGPoint(x: Double(from.x) + dx * t + nx * push, y: Double(from.y) + dy * t + ny * push)
        }
        return stroke(place, length: length, width: width, press, seed: seed, rag: rag, gap: gap)
    }

    /// でこぼこの丸
    public static func blot(_ rect: CGRect, seed: Int, rag: Double, count: Int = 18) -> Path {
        let big = Wobble(seed, every: 1.1), small = Wobble(seed + 9, every: 0.6)
        var points: [CGPoint] = []
        for index in 0..<count {
            let angle = Double(index) / Double(count) * 2 * .pi, size = 1 + rag * (big.at(Double(index)) * 0.7 + small.at(Double(index)) * 0.45)
            points.append(CGPoint(x: Double(rect.midX) + cos(angle) * Double(rect.width) / 2 * size, y: Double(rect.midY) + sin(angle) * Double(rect.height) / 2 * size))
        }
        return ring(points)
    }
}

// MARK: 形

/// 筆で引いた 1 本の線。太さは、囲みの短い方の辺。
public struct InkRule: Shape {
    var seed: Int
    var isVertical: Bool

    public init(seed: Int = 3, isVertical: Bool = false) {
        self.seed = seed
        self.isVertical = isVertical
    }

    public func path(in rect: CGRect) -> Path {
        let thick = Double(isVertical ? rect.width : rect.height) * 0.72
        let from = isVertical ? CGPoint(x: rect.midX, y: rect.minY) : CGPoint(x: rect.minX, y: rect.midY)
        let to = isVertical ? CGPoint(x: rect.midX, y: rect.maxY) : CGPoint(x: rect.maxX, y: rect.midY)
        guard hypot(to.x - from.x, to.y - from.y) > 2 else { return Path() }
        return Fude.line(from, to, width: thick, InkRule.press, bow: thick * 0.2, seed: seed, rag: 0.12, gap: 16)
    }

    private static let press: [Press] = [Press(0, 0.5), Press(0.05, 1), Press(0.4, 0.55), Press(0.75, 0.9), Press(1, 0.14)]
}

/// 4 本の線で囲む。角で、線が少し行きすぎる。
public struct InkFrame: Shape {
    var seed: Int
    /// 線の太さ
    var line: CGFloat
    /// 角で、行きすぎる長さ
    var over: CGFloat

    public init(seed: Int = 5, line: CGFloat = 2.4, over: CGFloat = 4) {
        self.seed = seed
        self.line = line
        self.over = over
    }

    public var animatableData: CGFloat {
        get { line }
        set { line = newValue }
    }

    public func path(in rect: CGRect) -> Path {
        let left = rect.minX + over + 1, right = rect.maxX - over - 1, top = rect.minY + over + 1, bottom = rect.maxY - over - 1, thick = Double(line)
        guard right > left, bottom > top else { return Path() }
        var path = Fude.line(CGPoint(x: rect.minX + 1, y: top), CGPoint(x: rect.maxX - 1, y: top), width: thick, InkFrame.first, bow: -1.2, seed: seed, gap: 12)
        path.addPath(Fude.line(CGPoint(x: right, y: rect.minY + 1), CGPoint(x: right, y: rect.maxY - 1), width: thick, InkFrame.second, bow: -1, seed: seed + 1, gap: 12))
        path.addPath(Fude.line(CGPoint(x: rect.minX + 1, y: bottom), CGPoint(x: rect.maxX - 1, y: bottom), width: thick, InkFrame.second, bow: 1.2, seed: seed + 2, gap: 12))
        path.addPath(Fude.line(CGPoint(x: left, y: rect.minY + 1), CGPoint(x: left, y: rect.maxY - 1), width: thick, InkFrame.first, bow: 1, seed: seed + 3, gap: 12))
        return path
    }

    private static let first: [Press] = [Press(0, 1.35), Press(0.5, 0.8), Press(1, 1)]
    private static let second: [Press] = [Press(0, 1.2), Press(0.5, 0.8), Press(1, 0.8)]
}

/// 太い筆で、一気に引いた帯。左は筆を入れた角、右は毛が分かれて、かすれる。
public struct InkSwath: Shape {
    var seed: Int
    /// かすれる所の長さ。高さの何倍か。
    var tail: Double

    public init(seed: Int = 2, tail: Double = 0.5) {
        self.seed = seed
        self.tail = tail
    }

    public func path(in rect: CGRect) -> Path {
        let w = Double(rect.width), h = Double(rect.height), hairs = 8
        guard h > 4, w > h * 1.3 else { return Fude.blot(rect, seed: seed, rag: 0.08) }
        var dice = Dice(seed), points: [CGPoint] = []
        let one = Wobble(seed, every: 2.2), two = Wobble(seed + 7, every: 2.6)
        let top = h * 0.09, low = h * 0.91, step = max(9, h * 0.24), from = h * 0.3, to = max(w - h * (tail + 0.12), from + step)
        func add(_ x: Double, _ y: Double) { points.append(CGPoint(x: Double(rect.minX) + x, y: Double(rect.minY) + y)) }
        add(h * 0.06, h * 0.33)
        add(h * 0.1, h * 0.26)
        add(h * 0.2, h * 0.1)
        let steps = max(Int((to - from) / step), 1)
        for index in 0...steps {
            let x = from + Double(index) * step
            if x < to { add(x, top + one.at(Double(index)) * h * 0.022 + sin((x - from) / (to - from) * .pi) * h * 0.02) }
        }
        let thick = (low - top) / Double(hairs)
        for hair in 0..<hairs {
            let y0 = top + thick * Double(hair), y1 = y0 + thick, y = (y0 + y1) / 2, middle = sin((Double(hair) + 0.5) / Double(hairs) * .pi)
            let long = (0.25 + 0.75 * dice.roll()) * tail * h * (0.62 + 0.38 * middle), tip = w - h * 0.06 - tail * h + long
            add(tip - h * 0.12, y0 + thick * 0.16)
            add(tip, y - thick * 0.12)
            add(tip, y + thick * 0.12)
            add(tip - h * 0.12, y1 - thick * 0.16)
            if hair < hairs - 1 {
                let notch = w - h * (0.06 + tail) - dice.roll() * h * 0.24
                add(notch + 3, y1 - 0.5)
                add(notch, y1)
                add(notch + 3, y1 + 0.5)
            }
        }
        for index in 0...steps {
            let x = to - Double(index) * step
            if x > from { add(x, low + two.at(Double(index)) * h * 0.022 - sin((x - from) / (to - from) * .pi) * h * 0.015) }
        }
        add(h * 0.24, h * 0.93)
        add(h * 0.12, h * 0.8)
        add(h * 0.03, h * 0.56)
        return Fude.ring(points)
    }
}

/// 石の判を、紙に押した形。ふちはまっすぐで、所々が欠け、角が少しつぶれている。
public struct SealShape: Shape {
    var seed: Int
    var inset: CGFloat
    /// 欠けた所の数
    var chips: Int

    public init(seed: Int = 4, inset: CGFloat = 0, chips: Int = 7) {
        self.seed = seed
        self.inset = inset
        self.chips = chips
    }

    private struct Chip {
        var at: Double
        var deep: Double
        var wide: Double
    }

    public func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: inset, dy: inset)
        guard box.width > 6, box.height > 6 else { return Path(box) }
        var dice = Dice(seed), chips: [Chip] = [], radii: [Double] = [], points: [CGPoint] = []
        let small = Double(min(box.width, box.height)), around = 2 * Double(box.width + box.height), step = max(2.2, small / 26)
        for _ in 0..<self.chips { chips.append(Chip(at: dice.roll() * around, deep: 0.6 + dice.roll() * small * 0.022, wide: 1.5 + dice.roll() * small * 0.035)) }
        for _ in 0..<4 { radii.append(max(2, small * 0.045) * (dice.roll() < 0.42 ? 1.5 + dice.roll() * 1.3 : 0.75 + dice.roll() * 0.5)) }
        let corners = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
        var passed = 0.0
        for side in 0..<4 {
            let from = corners[side], to = corners[(side + 1) % 4], length = Double(hypot(to.x - from.x, to.y - from.y))
            let ux = Double(to.x - from.x) / length, uy = Double(to.y - from.y) / length, start = radii[side], end = length - radii[(side + 1) % 4]
            // (-uy, ux) が、内側の向き
            func add(_ along: Double, _ deep: Double) {
                points.append(CGPoint(x: Double(from.x) + ux * along - uy * deep, y: Double(from.y) + uy * along + ux * deep))
            }
            add(start * 0.3, start * 0.3)
            var place = start
            while place < end {
                var deep = (dice.roll() - 0.35) * small * 0.0055
                for chip in chips {
                    let away = abs(passed + place - chip.at) / chip.wide
                    if away < 1 { deep = max(deep, chip.deep * (1 - away * away)) }
                }
                add(place, deep)
                place += step
            }
            add(end, 0)
            passed += length
        }
        return Fude.ring(points)
    }
}

/// 手ですいた紙。ふちが、少しでこぼこしている。
public struct Deckle: Shape {
    var seed: Int
    var rag: Double

    public init(seed: Int = 2, rag: Double = 1.4) {
        self.seed = seed
        self.rag = rag
    }

    public func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: 2, dy: 2)
        guard box.width > 12, box.height > 12 else { return Path(rect) }
        let wobble = Wobble(seed), corners = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
        var points: [CGPoint] = []
        for side in 0..<4 {
            let from = corners[side], to = corners[(side + 1) % 4], length = Double(hypot(to.x - from.x, to.y - from.y)), count = max(Int(length / 9), 1)
            let ux = Double(to.x - from.x) / length, uy = Double(to.y - from.y) / length
            for index in 0..<count {
                let along = length * Double(index) / Double(count), deep = wobble.at(Double(points.count)) * rag
                points.append(CGPoint(x: Double(from.x) + ux * along - uy * deep, y: Double(from.y) + uy * along + ux * deep))
            }
        }
        return Fude.ring(points)
    }
}

/// 墨のしみや、判の丸
public struct InkBlot: Shape {
    var seed: Int
    var rag: Double

    public init(seed: Int = 3, rag: Double = 0.05) {
        self.seed = seed
        self.rag = rag
    }

    public func path(in rect: CGRect) -> Path { Fude.blot(rect, seed: seed, rag: rag) }
}

/// かすれた線の、終わりの所。筆の毛が 1 本ずつ残した線が、だんだん切れていく。
public struct DryTail: Shape {
    var seed: Int
    var hairs: Int

    public init(seed: Int = 5, hairs: Int = 6) {
        self.seed = seed
        self.hairs = hairs
    }

    public func path(in rect: CGRect) -> Path {
        var dice = Dice(seed), path = Path()
        let width = Double(rect.width), height = Double(rect.height)
        guard width > 20 else { return path }
        for hair in 0..<hairs {
            let y = Double(rect.minY) + height * (Double(hair) + 0.5) / Double(hairs) + dice.shake(height * 0.05), thick = height / Double(hairs) * (0.5 + dice.roll() * 0.7)
            var x = dice.roll() * width * 0.03
            while x < width {
                let thirst = x / width, long = width * (0.08 + dice.roll() * 0.3) * (1.15 - thirst), end = min(x + long, width * (0.86 + dice.roll() * 0.14))
                if end - x > 4, dice.roll() < 1.1 - thirst { path.addPath(lens(Double(rect.minX) + x, Double(rect.minX) + end, y, thick * (1 - thirst * 0.6))) }
                x = max(end, x + 4) + width * (0.01 + dice.roll() * 0.08 * (0.3 + thirst))
            }
        }
        return path
    }

    /// 両はしの細い、1 本の毛の線
    private func lens(_ from: Double, _ to: Double, _ y: Double, _ thick: Double) -> Path {
        let middle = (from + to) / 2
        var path = Path()
        path.move(to: CGPoint(x: from, y: y))
        path.addQuadCurve(to: CGPoint(x: to, y: y), control: CGPoint(x: middle, y: y - thick))
        path.addQuadCurve(to: CGPoint(x: from, y: y), control: CGPoint(x: middle, y: y + thick))
        path.closeSubpath()
        return path
    }
}
