import MinutesArt
import SwiftUI

/// 星図の録音の画面。左に、声で光がのびる太陽の時計。まわりの輪が、授業の時間。右に印の札。
struct StarsRecording<Header: View, Clock: View, Note: View, Live: View, Marks: View, Tools: View, Stops: View>: View {
    var frame: RecordingFrame<Header, Clock, Note, Live, Marks, Tools, Stops>

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) { frame.header }.environment(\.lookIsBare, true).frame(minHeight: 54)
            if frame.isWide { wide } else { tall }
        }
        .padding(.horizontal, 30).padding(.top, 12).padding(.bottom, 24)
    }

    private var wide: some View {
        let right = max(400, (frame.size.width * 0.44).rounded()), left = frame.size.width - 60 - 34 - right
        let side = min(left, frame.size.height - 330)
        return HStack(spacing: 34) {
            VStack(spacing: 12) {
                frame.clock.frame(width: side, height: side)
                note
                frame.live.frame(maxHeight: .infinity)
            }
            controls.frame(width: right)
        }
    }

    private var tall: some View {
        let low = (frame.size.height * 0.39).rounded(), side = min(frame.size.width - 60, frame.size.height - low - 330)
        return VStack(spacing: 14) {
            frame.clock.frame(width: side, height: side)
            note
            frame.live.frame(maxHeight: .infinity)
            controls.frame(height: low)
        }
    }

    private var note: some View { frame.note.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }

    private var controls: some View {
        VStack(spacing: 16) {
            frame.marks
            HStack(spacing: 14) { frame.tools }
            frame.stops
        }
    }
}

/// 夜の円盤。まん中に時刻、そのまわりに声の光、いちばん外に授業の時間の輪。付けた印は、輪の上の星になる。
struct StarsMeter<Clock: View, Wave: View>: View {
    var level: Double
    @ViewBuilder var clock: Clock
    @ViewBuilder var wave: Wave
    @Environment(\.lookCourse) private var course

    var body: some View {
        GeometryReader { place in
            let side = min(place.size.width, place.size.height), zoom = side / 486
            ZStack {
                disc.frame(width: 412 * zoom, height: 412 * zoom)
                wave.frame(width: 412 * zoom, height: 412 * zoom)
                CourseRing(progress: course.progress ?? 0, zoom: zoom)
                ForEach(course.points) { point in
                    CoursePoint(name: point.name, size: 27 * zoom).position(CourseRing.point(point.place, side))
                }
                if let progress = course.progress { ArtView("sun").frame(width: 46 * zoom, height: 46 * zoom).position(CourseRing.point(progress, side)) }
                clock.scaleEffect(zoom).frame(width: 200 * zoom, height: 90 * zoom)
            }
            .frame(width: side, height: side)
            .position(x: place.size.width / 2, y: place.size.height / 2)
            .animation(Look.shared.moves ? .spring(duration: 0.6, bounce: 0.3) : nil, value: course.points)
        }
    }

    private var disc: some View {
        let deep: Color = Paper.named("skyDeep"), edge: Color = Paper.named("skyEdge")
        return Circle().fill(RadialGradient(stops: [.init(color: deep, location: 0), .init(color: deep, location: 0.72), .init(color: edge, location: 1)], center: .center, startRadius: 0, endRadius: 210))
            .overlay { Circle().strokeBorder(Paper.margin, lineWidth: 1.6) }
    }
}

/// 授業の始まりから終わりまでの輪。上から右回り。
private struct CourseRing: View {
    var progress: Double
    var zoom: CGFloat

    var body: some View {
        ZStack {
            CourseTicks(zoom: zoom).stroke(Paper.margin, style: StrokeStyle(lineWidth: 1.4 * zoom, lineCap: .round))
            Circle().stroke(Paper.margin, style: StrokeStyle(lineWidth: 1.6 * zoom, lineCap: .round, dash: [0.1, 5.2 * zoom])).padding(20 * zoom)
            Circle().trim(from: 0, to: min(max(progress, 0), 1)).stroke(Paper.named("spot"), style: StrokeStyle(lineWidth: 3.4 * zoom, lineCap: .round)).rotationEffect(.degrees(-90)).padding(20 * zoom)
        }
    }

    /// 輪の上の場所
    static func point(_ ratio: Double, _ side: CGFloat) -> CGPoint {
        let angle = (min(max(ratio, 0), 1) - 0.25) * 2 * .pi, radius = side * 223 / 486
        return CGPoint(x: side / 2 + radius * cos(angle), y: side / 2 + radius * sin(angle))
    }
}

/// 1 分ごとの目盛り。5 分ごとに長い。
private struct CourseTicks: Shape {
    var zoom: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for index in 0..<50 {
            let angle = Double(index) * .pi / 25 - .pi / 2, near = 209.5 * zoom, far = (index % 5 == 0 ? 218 : 213.5) * zoom, x = cos(angle), y = sin(angle)
            path.move(to: CGPoint(x: rect.midX + near * x, y: rect.midY + near * y))
            path.addLine(to: CGPoint(x: rect.midX + far * x, y: rect.midY + far * y))
        }
        return path
    }
}

/// 付けた印。輪の上に、光りながら現れる。
private struct CoursePoint: View {
    var name: String
    var size: CGFloat

    var body: some View {
        ArtImage("mark." + name).frame(width: size, height: size)
            .background { Circle().fill(Paper.page).padding(-2) }
            .transition(.scale(scale: 4).combined(with: .opacity))
    }
}

/// 円盤のまん中の時刻。1 時間をこえると、数字が増えるので細くする。
struct StarsDigits: View {
    var text: String

    var body: some View {
        let isLong = text.count > 5
        ArtDigits(text: text, size: isLong ? CGSize(width: 32, height: 56) : CGSize(width: 45, height: 78), colon: isLong ? 14 : 20, spacing: 0)
    }
}

/// 印のボタン。昔の星図の札に、印の絵とラテン語。押すと、札の中が光る。
struct StarsMark: View {
    var name: String
    var label: String
    var count: Int
    var isPressed: Bool

    var body: some View {
        VStack(spacing: 5) {
            ArtImage("mark." + name).frame(minWidth: 30, maxWidth: 86, minHeight: 30, maxHeight: 86)
            Text(label).font(Look.shared.font(25, relativeTo: .title2)).foregroundStyle(Paper.ink).lineLimit(1).minimumScaleFactor(0.5)
            LatinText(latin)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { panel }
        .overlay(alignment: .topLeading) { MarkChain(count: count).padding(.leading, 13).padding(.top, 10) }
        .overlay(alignment: .topTrailing) { number.padding(.trailing, 18).padding(.top, 13) }
        .scaleEffect(isPressed ? 0.98 : 1)
        .animation(.spring(duration: 0.2), value: isPressed)
    }

    private var panel: some View {
        let color: Color = Paper.named(name), isNight = Look.shared.isNight
        let light = RadialGradient(colors: [color.opacity(isPressed ? 0.7 : isNight ? 0.36 : 0.3), color.opacity(0)], center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: isPressed ? 220 : 150)
        return StarsPlate().overlay { Notched(notch: 12, inset: 5).fill(light) }.overlay { flash }
    }

    /// 印を付けた時に、1 度だけ光る
    private var flash: some View {
        Notched(notch: 12, inset: 5).fill(Paper.named("spot"))
            .phaseAnimator([0.0, 0.7], trigger: Look.shared.moves ? count : 0) { view, light in view.opacity(light) } animation: { light in light > 0 ? .easeOut(duration: 0.08) : .easeIn(duration: 0.6) }
    }

    @ViewBuilder private var number: some View {
        if count > 0 {
            Text("\(count)").font(Look.shared.font(23)).monospacedDigit().foregroundStyle(Paper.accent).contentTransition(.numericText())
                .animation(.spring(duration: 0.3), value: count)
        }
    }

    private var latin: String {
        switch name {
        case "important": "NOTA BENE"
        case "exam": "EXAMEN"
        case "homework": "PENSVM"
        default: "OBSCVRVM"
        }
    }
}

/// 印の数だけ、小さな星がつながる
private struct MarkChain: View {
    var count: Int

    var body: some View {
        let light: Color = Paper.named("spot"), line: Color = Paper.margin
        Canvas { context, size in
            let heights: [CGFloat] = [0.34, 0.7, 0.28, 0.6, 0.3, 0.72, 0.4]
            let points: [CGPoint] = heights.prefix(count).enumerated().map { item in CGPoint(x: 8 + CGFloat(item.offset) * 16, y: size.height * item.element) }
            context.stroke(StarsThread.chain(points, gap: 5), with: .color(line), lineWidth: 1.1)
            for point in points { context.fill(Glint.path(point, 6.5, 0.24), with: .color(light)) }
        }
        .frame(width: 114, height: 28)
        .accessibilityHidden(true)
    }
}
