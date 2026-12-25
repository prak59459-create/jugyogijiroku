import MinutesArt
import SwiftUI

/// 空を手で回した角度。回している間に描き直すのは、早見盤と、その説明だけにする。
@MainActor @Observable
final class SkyHold {
    /// 指で回した角度（度）。右回りがプラス。
    var pull = 0.0
    var isHeld = false

    /// 時計を何時間進めたことになるか。空は左回りに回る。
    var hours: Double { -pull / 15 }
}

/// 星座早見盤。今の空が回り、太陽の針が時刻を指す。まわりの輪に、今日の授業。
struct SkyDial: View {
    var sky: Heavens
    var stops: [LessonStop]
    var hold: SkyHold
    @State private var last: Double?
    @State private var meteors = 0

    var body: some View {
        GeometryReader { place in
            let side = min(place.size.width, place.size.height)
            ZStack {
                Circle().fill(Paper.named("skyEdge")).shadow(color: .black.opacity(0.4), radius: 12, y: 8).padding(2)
                SkyTurning(sky: sky, angle: hold.pull - sky.turn, side: side)
                SkyDaylight(sky: sky, hold: hold, side: side)
                ArtImage("dial.plate")
                if meteors > 0 { ArtView("dial.meteor", turn: meteors).rotationEffect(.degrees(Double(meteors * 47 % 120) - 40)).clipShape(SkyWindow()) }
                ArtImage("dial.ring")
                ForEach(Array(stops.enumerated()), id: \.offset) { item in DialLesson(stop: item.element, side: side) }
                DialHand(sky: sky, pull: hold.pull, side: side)
            }
            .frame(width: side, height: side)
            .contentShape(.circle)
            .onTapGesture { if Look.shared.moves { meteors += 1 } }
            .gesture(turning(CGPoint(x: side / 2, y: side / 2)))
            .position(x: place.size.width / 2, y: place.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("今の空。太陽は\(sky.sunSign)、月は\(sky.moonSign)")
        .accessibilityAddTraits(.isImage)
    }

    /// 指でつまんで回す。はなすと、今の空へ戻る。
    private func turning(_ center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { drag in
                let angle = atan2(drag.location.y - center.y, drag.location.x - center.x) * 180 / .pi
                if let last {
                    var step = Double(angle) - last
                    if step > 180 { step -= 360 }
                    if step < -180 { step += 360 }
                    hold.pull += step
                }
                hold.isHeld = true
                last = Double(angle)
            }
            .onEnded { _ in
                last = nil
                hold.isHeld = false
                withAnimation(Look.shared.moves ? .spring(duration: 1.5, bounce: 0.22) : nil) { hold.pull = 0 }
            }
    }
}

/// 星と、月と、惑星。まとめて回る。
private struct SkyTurning: View {
    var sky: Heavens
    var angle: Double
    var side: CGFloat

    var body: some View {
        let radius = side * 236 / 600, moon = side * 0.05
        ZStack {
            ArtImage("sky.disc")
            ArtView("dial.glints")
            ForEach(sky.planets) { planet in
                Circle().fill(Paper.named(planet.color)).overlay { Circle().stroke(Paper.named("skyEdge"), lineWidth: 1.2) }
                    .frame(width: side * 0.016, height: side * 0.016)
                    .offset(Heavens.place(planet.spot, radius: radius))
            }
            MoonFace(age: sky.age).frame(width: moon, height: moon).rotationEffect(.degrees(-angle)).offset(Heavens.place(sky.moon, radius: radius))
        }
        .frame(width: side, height: side)
        .rotationEffect(.degrees(angle))
    }
}

/// 日がのぼっている間、太陽のまわりを明るくする
private struct SkyDaylight: View {
    var sky: Heavens
    var hold: SkyHold
    var side: CGFloat

    var body: some View {
        let far = Heavens.distance(sky.sun.dec) * side * 236 / 600, up = sky.sunHeight(after: hold.hours), strength = min(max((up + 9) / 18, 0), 1)
        let blue: Color = Paper.named("starBlue"), gold: Color = Paper.named("sunLight")
        let light = RadialGradient(
            stops: [.init(color: gold.opacity(0.55), location: 0), .init(color: blue.opacity(0.42), location: 0.16), .init(color: blue.opacity(0.13), location: 0.7), .init(color: blue.opacity(0.05), location: 1)],
            center: .center, startRadius: 0, endRadius: side * 0.62)
        Rectangle().fill(light).frame(width: side * 1.3, height: side * 1.3)
            .offset(y: far)
            .rotationEffect(.degrees(DialHand.angle(sky, hold.pull)))
            .frame(width: side, height: side)
            .clipShape(SkyWindow())
            .opacity(strength)
    }
}

/// 地平線の内側の形。design/stars.js の windowAt と同じ計算。
struct SkyWindow: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = Double(min(rect.width, rect.height)) * 236 / 600, slope = tan(Heavens.latitude * .pi / 180)
        var points: [CGPoint] = []
        for index in 0..<72 {
            let angle = Double(index) * .pi / 36, dec = atan(-cos(angle) / slope) * 180 / .pi, far = Heavens.distance(dec) * radius
            points.append(CGPoint(x: Double(rect.midX) + far * sin(angle), y: Double(rect.midY) + far * cos(angle)))
        }
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }
}

/// 時刻の輪の、場所。いちばん下が 12 時で、左が朝、右が夕方。
private enum DialRing {
    /// 時刻から、角度。右が 0 で、右回り。
    static func angle(_ hour: Double) -> Double { (90 - (hour - 12) * 15) * .pi / 180 }

    static func point(_ hour: Double, _ radius: CGFloat, _ center: CGPoint) -> CGPoint {
        CGPoint(x: center.x + radius * cos(angle(hour)), y: center.y + radius * sin(angle(hour)))
    }
}

/// 授業 1 つ分の、色の弧
private struct DialLesson: View {
    var stop: LessonStop
    var side: CGFloat

    var body: some View {
        let from = Double(stop.start) / 60 + 0.04, to = Double(stop.end) / 60 - 0.04, zoom = side / 600, radius = 266.5 * zoom
        ZStack {
            DialArc(from: from, to: to, radius: radius).stroke(stop.color, lineWidth: (stop.isNow ? 18 : 14) * zoom)
            Text(Latin.roman(stop.number)).font(Look.shared.font(13 * zoom)).foregroundStyle(Paper.card)
                .position(DialRing.point((from + to) / 2, radius, CGPoint(x: side / 2, y: side / 2)))
        }
        .opacity(stop.isOver ? 0.5 : 1)
    }
}

private struct DialArc: Shape {
    var from: Double
    var to: Double
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.addLines((0...12).map { DialRing.point(from + (to - from) * Double($0) / 12, radius, center) })
        return path
    }
}

/// 太陽の針。時刻の輪を指し、太陽は針の上の、その日の高さの所にいる。
private struct DialHand: View {
    var sky: Heavens
    var pull: Double
    var side: CGFloat

    static func angle(_ sky: Heavens, _ pull: Double) -> Double { (12 - sky.hour) * 15 + pull }

    var body: some View {
        let far = Heavens.distance(sky.sun.dec) * side * 236 / 600, sun = side * 0.074
        ZStack {
            ArtImage("dial.hand")
            ArtView("sun").frame(width: sun, height: sun).offset(y: far)
        }
        .frame(width: side, height: side)
        .rotationEffect(.degrees(DialHand.angle(sky, pull)))
    }
}

// MARK: 月

/// 今日の月の形。欠けた所は、うっすら見える。
struct MoonFace: View {
    var age: Double

    var body: some View {
        ZStack {
            ArtImage("moon.dark")
            ArtImage("moon").mask { MoonLit(age: age) }
        }
    }
}

/// 光っている所の形
private struct MoonLit: Shape {
    var age: Double

    func path(in rect: CGRect) -> Path {
        let phase = age / 29.53 * 2 * Double.pi, side: Double = phase < .pi ? 1 : -1, bend = cos(phase), radius = Double(min(rect.width, rect.height)) * 0.42
        var points: [CGPoint] = []
        for index in 0...24 {
            let angle = (Double(index) / 24 - 0.5) * .pi
            points.append(CGPoint(x: Double(rect.midX) + side * radius * cos(angle), y: Double(rect.midY) + radius * sin(angle)))
        }
        for index in (0...24).reversed() {
            let angle = (Double(index) / 24 - 0.5) * .pi
            points.append(CGPoint(x: Double(rect.midX) + side * bend * radius * cos(angle), y: Double(rect.midY) + radius * sin(angle)))
        }
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }
}

/// 太陽と月がどの星座にいるか。空を回している間は、その時刻と、南に見える星座。
struct SkyCaption: View {
    var sky: Heavens
    var hold: SkyHold
    var alignment: HorizontalAlignment = .center

    var body: some View {
        VStack(alignment: alignment, spacing: 7) {
            Text(words).font(Look.shared.font(16, relativeTo: .subheadline)).foregroundStyle(Paper.ink).lineLimit(1).minimumScaleFactor(0.7).contentTransition(.numericText())
            LatinText(latin)
        }
        .accessibilityHidden(true)
    }

    private var words: String {
        guard hold.isHeld else { return "太陽は \(sky.sunSign)、月は \(sky.moonSign)" }
        let hour = sky.hour + hold.hours, clock = hour - (hour / 24).rounded(.down) * 24, minutes = Int(clock * 60)
        let time = String(format: "%d:%02d", minutes / 60, minutes % 60)
        return sky.sunHeight(after: hold.hours) > -4 ? "\(time) の空" : "\(time) の空　南に \(sky.southern(after: hold.hours))"
    }

    private var latin: String {
        let day = Int(sky.age.rounded())
        return hold.isHeld ? "SPHAERA COELESTIS" : "LVNA \(day) · SIDERA HODIERNA"
    }
}
