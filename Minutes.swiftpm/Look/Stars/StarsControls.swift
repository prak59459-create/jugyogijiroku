import MinutesArt
import SwiftUI

/// 角をえぐった札のボタン。押すと、縁の星が光る。
struct StarsButton: View {
    var configuration: ButtonStyleConfiguration
    var isMain: Bool
    var color: Color?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let isLarge = controlSize == .large || controlSize == .extraLarge, isPressed = configuration.isPressed
        let ink: Color = isMain ? Paper.on(color) : color ?? Paper.ink
        configuration.label
            .font(Look.shared.font(isLarge ? 19 : 16.5))
            .foregroundStyle(ink)
            .environment(\.lookIconColor, ink)
            .padding(.horizontal, isLarge ? 20 : 15)
            .frame(minHeight: isLarge ? 50 : 40)
            .background { back(isPressed) }
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.42)
            .scaleEffect(isPressed ? 0.975 : 1)
            .animation(.spring(duration: 0.2), value: isPressed)
    }

    private func back(_ isPressed: Bool) -> some View {
        let fill: Color = isMain ? color ?? Paper.accent : Paper.card
        let line: Color = isMain ? Paper.named("brassLight") : Paper.margin
        let shine = LinearGradient(colors: [.white.opacity(isMain ? 0.2 : 0.06), .white.opacity(0)], startPoint: .top, endPoint: .center)
        return Notched(notch: 7).fill(fill)
            .overlay { Notched(notch: 7).fill(shine) }
            .overlay { Notched(notch: 7).fill(Paper.named("spot").opacity(isPressed ? 0.25 : 0)) }
            .overlay { Notched(notch: 7).stroke(line, lineWidth: 1.4) }
    }
}

/// 絵だけの丸いボタン。金の円盤に、目盛りを刻む。
struct StarsDisc: View {
    var body: some View {
        let shine = LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0), .black.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
        Circle().fill(Paper.accent)
            .overlay { Circle().fill(shine) }
            .overlay { DiscTicks().stroke(Paper.onAccent.opacity(0.55), lineWidth: 1).padding(2.5) }
            .overlay { Circle().strokeBorder(Paper.named("brassLight"), lineWidth: 1.4) }
    }
}

private struct DiscTicks: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2
        var path = Path()
        for index in 0..<36 {
            let angle = Double(index) * .pi / 18, near = radius - (index % 3 == 0 ? 4.5 : 2.6), x = cos(angle), y = sin(angle)
            path.move(to: CGPoint(x: rect.midX + near * x, y: rect.midY + near * y))
            path.addLine(to: CGPoint(x: rect.midX + radius * x, y: rect.midY + radius * y))
        }
        return path
    }
}

/// 一覧の見出し。星と、右へ消えていく線。
struct StarsCaption: View {
    var text: String

    var body: some View {
        HStack(spacing: 8) {
            Glint(pinch: 0.18).fill(Paper.named("spot")).frame(width: 11, height: 11)
            Text(text).font(Look.shared.font(16, relativeTo: .subheadline)).foregroundStyle(Paper.faint).layoutPriority(1)
            LinearGradient(colors: [Paper.margin.opacity(0.7), Paper.margin.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(height: 1).frame(maxWidth: 160)
        }
        .padding(.bottom, 4)
    }
}

/// 一覧の 1 行。選んだ行は、左から光がさす。
struct StarsRow: View {
    var isSelected: Bool

    var body: some View {
        if isSelected {
            StarsGlow()
        } else {
            Paper.rule.frame(height: 1).padding(.horizontal, 16)
        }
    }
}

/// 上と下を金の線で区切った、左から光がさす帯
struct StarsGlow: View {
    var body: some View {
        let light: Color = Paper.named("spot")
        LinearGradient(colors: [light.opacity(0.3), light.opacity(0.05)], startPoint: .leading, endPoint: .trailing)
            .overlay(alignment: .top) { light.frame(height: 1.4) }
            .overlay(alignment: .bottom) { light.frame(height: 1.4) }
    }
}

/// スイッチ。入れると、夜が明けて、月が太陽になる。
struct StarsSwitch: View {
    var isOn: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            ArtImage("switch.night")
            ArtImage("switch.day").opacity(isOn ? 1 : 0)
            ZStack {
                ArtImage("knob.moon").opacity(isOn ? 0 : 1).rotationEffect(.degrees(isOn ? 180 : 0))
                ArtImage("knob.sun").opacity(isOn ? 1 : 0).rotationEffect(.degrees(isOn ? 0 : -180))
            }
            .frame(width: 30, height: 30)
            .offset(x: isOn ? 27 : 1)
        }
    }
}

/// 再生の線。目盛りの付いた定規の上を、太陽が動く。
struct StarsSlider: View {
    var ratio: Double
    var width: CGFloat
    var isHeld: Bool

    var body: some View {
        let here = width * ratio, sun: CGFloat = isHeld ? 46 : 36
        ZStack(alignment: .leading) {
            RulerTicks().stroke(Paper.margin.opacity(0.75), style: StrokeStyle(lineWidth: 1.1, lineCap: .round)).frame(height: 24)
            Capsule().fill(Paper.margin.opacity(0.5)).frame(height: 2)
            Capsule().fill(Paper.named("spot")).frame(width: max(here, 0.1), height: 4)
            ArtView("sun").frame(width: sun, height: sun).offset(x: here - sun / 2)
        }
        .animation(.spring(duration: 0.22), value: isHeld)
    }
}

/// 線の下に並ぶ目盛り。端とまん中は長い。
private struct RulerTicks: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for index in 0...40 {
            let x = rect.minX + rect.width * CGFloat(index) / 40, length: CGFloat = index % 10 == 0 ? 11 : index % 5 == 0 ? 8 : 4.5
            path.move(to: CGPoint(x: x, y: rect.midY))
            path.addLine(to: CGPoint(x: x, y: rect.midY + length))
        }
        return path
    }
}

/// 進み具合。ほうき星が、点線の道を進む。
struct StarsProgress: View {
    var ratio: Double

    var body: some View {
        GeometryReader { place in
            let left: CGFloat = 6, right = place.size.width - 12, here = left + (right - left) * min(max(ratio, 0), 1), y = place.size.height / 2
            Path { path in
                path.move(to: CGPoint(x: here, y: y))
                path.addLine(to: CGPoint(x: right, y: y))
            }
            .stroke(Paper.margin, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [0.1, 5.5]))
            Circle().stroke(Paper.margin, lineWidth: 1.4).frame(width: 9, height: 9).position(x: right + 6, y: y)
            // 尾が左の端から出ないように、進むほど長くする
            ArtView("comet").frame(width: 96, height: 32).mask(alignment: .trailing) { Rectangle().frame(width: min(max(here + 22, 1), 96)) }
                .position(x: here - 25.6, y: y)
        }
        .frame(height: 30)
    }
}

/// 続けて録った日数。1 日に 1 つ、星がつながる。
struct StarsStreak: View {
    var days: Int

    var body: some View {
        HStack(spacing: 10) {
            StreakChain(count: min(max(days, 0), 7)).frame(width: 118, height: 26)
            Text("\(days)日続けて録音").font(Look.shared.font(16)).foregroundStyle(Paper.faint)
        }
        .lineLimit(1)
        .contentShape(.rect)
    }
}

/// 1 週間分の星。録った日の数だけ、ともる。
private struct StreakChain: View {
    var count: Int

    var body: some View {
        let light: Color = Paper.named("spot"), line: Color = Paper.margin
        Canvas { context, size in
            let heights: [CGFloat] = [0.72, 0.3, 0.52, 0.2, 0.62, 0.36, 0.7]
            let points: [CGPoint] = heights.enumerated().map { item in CGPoint(x: 8 + (size.width - 16) * CGFloat(item.offset) / 6, y: size.height * item.element) }
            context.stroke(StarsThread.chain(Array(points.prefix(count)), gap: 5), with: .color(light), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            for (index, point) in points.enumerated() {
                if index < count {
                    context.fill(Glint.path(point, 7, 0.24), with: .color(light))
                } else {
                    context.stroke(Path(ellipseIn: CGRect(x: point.x - 2.4, y: point.y - 2.4, width: 4.8, height: 4.8)), with: .color(line), lineWidth: 1.2)
                }
            }
        }
    }
}
