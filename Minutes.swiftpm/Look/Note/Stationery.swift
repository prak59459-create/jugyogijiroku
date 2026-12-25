import SwiftUI

/// ペンで引いた、角の丸い枠。少しだけ、ゆがんでいる。
struct PenSlip: Shape {
    var radius: CGFloat = 15
    var seed = 1
    /// 書き終わりを、書き始めの先まで延ばす（塗る時は延ばさない）
    var isOpen = false

    func path(in rect: CGRect) -> Path {
        func shake(_ index: Int) -> CGFloat { CGFloat(sin(Double(seed) * 12.9 + Double(index) * 78.2)) * 0.9 }
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x, y: rect.minY + y) }
        let w = rect.width, h = rect.height, r = max(2, min(radius, min(w, h) / 2 - 1)), k = r * 0.45
        let left: CGFloat = 1, top: CGFloat = 1, right = w - 1, bottom = h - 1
        let start = at(r + 4, top + shake(1))
        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: at(right - r, top + shake(3)), control: at(w / 2, top - 0.7 + shake(2)))
        path.addCurve(to: at(right + shake(4), top + r), control1: at(right - k, top + shake(3)), control2: at(right + shake(4), top + k))
        path.addQuadCurve(to: at(right + shake(6), bottom - r), control: at(right + 0.6 + shake(5), h / 2))
        path.addCurve(to: at(right - r, bottom + shake(7)), control1: at(right + shake(6), bottom - k), control2: at(right - k, bottom + shake(7)))
        path.addQuadCurve(to: at(left + r, bottom + shake(9)), control: at(w / 2, bottom + 0.8 + shake(8)))
        path.addCurve(to: at(left + shake(10), bottom - r), control1: at(left + k, bottom + shake(9)), control2: at(left + shake(10), bottom - k))
        path.addQuadCurve(to: at(left + shake(12), top + r), control: at(left - 0.6 + shake(11), h / 2))
        if isOpen {
            path.addCurve(to: at(r + 10, top + 0.8 + shake(13)), control1: at(left + shake(12), top + k), control2: at(left + k, top + 1.2 + shake(13)))
        } else {
            path.addCurve(to: start, control1: at(left + shake(12), top + k), control2: at(left + k, top + shake(1)))
            path.closeSubpath()
        }
        return path
    }
}

/// 紙の色で塗り、ペンで囲んだ枠
struct PenBox: View {
    var color: Color = Paper.ink
    var fill: Color = Paper.card
    var width: CGFloat = 1.7
    var radius: CGFloat = 15
    var seed = 1

    var body: some View {
        PenSlip(radius: radius, seed: seed).fill(fill)
            .overlay { PenSlip(radius: radius, seed: seed, isOpen: true).stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)) }
    }
}

/// 蛍光ペンの線。progress の分だけ、左から引く。
struct MarkerLine: Shape {
    var progress: Double = 1

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard progress > 0, rect.width > rect.height else { return Path() }
        let half = rect.height / 2
        var line = Path()
        line.move(to: CGPoint(x: rect.minX + half, y: rect.midY + 1.5))
        line.addQuadCurve(to: CGPoint(x: rect.maxX - half, y: rect.midY - 1), control: CGPoint(x: rect.midX, y: rect.midY - 2.5))
        return line.trimmedPath(from: 0, to: progress).strokedPath(StrokeStyle(lineWidth: rect.height, lineCap: .round))
    }
}

/// 出てきた時に、左から右へ引く蛍光ペン
struct Marker: View {
    var color: Color
    var delay: Double = 0
    @State private var isDrawn = false

    var body: some View {
        let moves = Look.shared.moves
        MarkerLine(progress: isDrawn || !moves ? 1 : 0).fill(color)
            .onAppear {
                guard moves else { return isDrawn = true }
                withAnimation(.timingCurve(0.45, 0.05, 0.35, 1, duration: 0.4).delay(delay)) { isDrawn = true }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 付せんの形。右下の角がめくれている。
struct StickySheet: Shape {
    var curl: CGFloat = 22

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - curl))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - curl, y: rect.maxY), control: CGPoint(x: rect.maxX - curl * 0.5, y: rect.maxY - curl * 0.4))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// 付せんの、めくれた角
struct StickyCurl: Shape {
    var curl: CGFloat = 22

    func path(in rect: CGRect) -> Path {
        let x = rect.maxX, y = rect.maxY
        var path = Path()
        path.move(to: CGPoint(x: x, y: y - curl))
        path.addQuadCurve(to: CGPoint(x: x - curl * 0.96, y: y - curl * 0.86), control: CGPoint(x: x - curl * 0.9, y: y - curl * 1.02))
        path.addQuadCurve(to: CGPoint(x: x - curl, y: y), control: CGPoint(x: x - curl * 0.78, y: y - curl * 0.4))
        path.addQuadCurve(to: CGPoint(x: x, y: y - curl), control: CGPoint(x: x - curl * 0.42, y: y - curl * 0.5))
        path.closeSubpath()
        return path
    }
}

/// 付せん 1 枚
struct Sticky: View {
    var color: Color
    var curl: CGFloat = 22

    var body: some View {
        let light = LinearGradient(stops: [.init(color: .black.opacity(0.12), location: 0), .init(color: .black.opacity(0), location: 0.13), .init(color: .white.opacity(0.12), location: 1)], startPoint: .top, endPoint: .bottom)
        StickySheet(curl: curl).fill(color)
            .overlay { StickySheet(curl: curl).fill(light) }
            .overlay { StickyCurl(curl: curl).fill(color) }
            .overlay { StickyCurl(curl: curl).fill(Color.black.opacity(0.16)) }
            .compositingGroup()
            .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
            .shadow(color: .black.opacity(0.2), radius: 6, y: 5)
    }
}

/// マスキングテープ。両端は、手でちぎった形。
struct WashiTape: View {
    enum Pattern: Int {
        case slant, dots, bars, plain
    }

    var color: Color
    var pattern = Pattern.slant

    var body: some View {
        let light = Color.white.opacity(0.45)
        TapeEdge().fill(color)
            .overlay {
                Canvas { context, size in
                    switch pattern {
                    case .slant:
                        var lines = Path()
                        for x in stride(from: -size.height, to: size.width, by: 13) {
                            lines.move(to: CGPoint(x: x, y: size.height + 2))
                            lines.addLine(to: CGPoint(x: x + size.height + 4, y: -2))
                        }
                        context.stroke(lines, with: .color(light), lineWidth: 5)
                    case .dots:
                        var dots = Path()
                        for (row, y) in stride(from: CGFloat(6), to: size.height, by: 11).enumerated() {
                            for x in stride(from: CGFloat(row % 2 == 0 ? 7 : 13), to: size.width, by: 12) { dots.addEllipse(in: CGRect(x: x - 2, y: y - 2, width: 4, height: 4)) }
                        }
                        context.fill(dots, with: .color(.white.opacity(0.75)))
                    case .bars:
                        var bars = Path()
                        for x in stride(from: CGFloat(5), to: size.width, by: 12) { bars.addRect(CGRect(x: x, y: 0, width: 5, height: size.height)) }
                        context.fill(bars, with: .color(light))
                    case .plain: break
                    }
                }
            }
            .clipShape(TapeEdge())
            .opacity(0.88)
            .shadow(color: .black.opacity(0.1), radius: 1, y: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct TapeEdge: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let teeth = 5, step = rect.height / CGFloat(teeth)
        path.move(to: CGPoint(x: rect.minX + 2.5, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - 2.5, y: rect.minY))
        for index in 1...teeth { path.addLine(to: CGPoint(x: rect.maxX - (index % 2 == 0 ? 2.5 : 0), y: rect.minY + step * CGFloat(index))) }
        for index in (0..<teeth).reversed() { path.addLine(to: CGPoint(x: rect.minX + (index % 2 == 0 ? 2.5 : 0), y: rect.minY + step * CGFloat(index))) }
        path.closeSubpath()
        return path
    }
}

/// メモ帳から切り取った紙。上の辺に、ミシン目の跡が残る。
struct MemoSheet: Shape {
    func path(in rect: CGRect) -> Path {
        let count = max(Int(rect.width / 11), 1), step = rect.width / CGFloat(count), top = rect.minY + 4
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: top))
        for index in 0..<count {
            let center = rect.minX + step * (CGFloat(index) + 0.5)
            path.addLine(to: CGPoint(x: center - 3, y: top))
            path.addArc(center: CGPoint(x: center, y: top), radius: 3, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: top))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// 右の端が、燕尾に切れた札
struct RibbonFlag: Shape {
    var notch: CGFloat = 9
    /// 下が切れている時は true
    var isHanging = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        if isHanging {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - notch))
        } else {
            path.addLine(to: CGPoint(x: rect.maxX - notch, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
