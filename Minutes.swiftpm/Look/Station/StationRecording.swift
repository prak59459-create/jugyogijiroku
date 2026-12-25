import MinutesArt
import SwiftUI

/// 駅の録音の画面。上に行き先の看板、左に反転フラップの時計と車窓、右に光る看板のボタン、下に路線。
struct StationRecording<Header: View, Clock: View, Note: View, Live: View, Marks: View, Tools: View, Stops: View>: View {
    var frame: RecordingFrame<Header, Clock, Note, Live, Marks, Tools, Stops>

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if frame.isWide {
                    HStack(spacing: 26) {
                        VStack(spacing: 14) { sound }
                        controls.frame(width: max(400, (frame.size.width * 0.42).rounded()))
                    }
                } else {
                    VStack(spacing: 18) {
                        VStack(spacing: 14) { sound }
                        controls.frame(height: (frame.size.height * 0.37).rounded())
                    }
                }
            }
            .padding(.horizontal, 28).padding(.top, 18).padding(.bottom, 16)
            StationRoute(progress: frame.progress)
        }
    }

    /// 天井からつった、行き先の看板
    private var header: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 1) {
                Text("ただいま")
                Text("Now")
            }
            .font(.system(size: 13)).foregroundStyle(Paper.named("plateFaint")).accessibilityHidden(true)
            HStack(spacing: 14) { frame.header }
        }
        .environment(\.lookSurface, .plate)
        .foregroundStyle(Paper.named("onPlate"))
        .padding(.leading, 20).padding(.trailing, 14).padding(.top, 8).padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .background {
            StationPlate(radius: 10)
                .overlay(alignment: .bottom) { Paper.named("line").frame(height: 7) }
                .clipShape(.rect(cornerRadius: 10))
        }
        .background(alignment: .top) {
            HStack {
                StationPole()
                Spacer()
                StationPole()
            }
            .padding(.horizontal, 110)
            .offset(y: -StationSign.drop + 1)
        }
        .padding(.horizontal, 28).padding(.top, 12)
    }

    @ViewBuilder private var sound: some View {
        frame.clock
        frame.note
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                LookIcon("speaker.wave.2", color: .white)
                Text("車内放送").font(Look.shared.font(15))
                Text("Announcement").font(.system(size: 12)).opacity(0.85)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Paper.named("line"))
            .accessibilityHidden(true)
            frame.live.environment(\.lookIsBare, true)
        }
        .clipShape(.rect(cornerRadius: 9))
        // 影は、文字に付かないように、後ろの板だけに付ける
        .background { RoundedRectangle(cornerRadius: 9).fill(Paper.card).shadow(color: .black.opacity(0.15), radius: 5, y: 3) }
    }

    private var controls: some View {
        VStack(spacing: 14) {
            frame.marks
            HStack(spacing: 14) { frame.tools }
            frame.stops
        }
    }
}

/// 録音中かどうかを、案内板の赤い字で出す
struct StationLamp: View {
    var text: String
    var isRunning: Bool

    var body: some View {
        HStack(spacing: 5) {
            if isRunning { ArtView("recDot").frame(width: 34, height: 34) }
            Text(text).font(Look.shared.dots(23, relativeTo: .title3)).lineLimit(1).fixedSize()
                .foregroundStyle(Paper.named(isRunning ? "ledRed" : "led"))
                .padding(.leading, isRunning ? 0 : 10)
        }
        .padding(.leading, 5).padding(.trailing, 13).padding(.vertical, 3)
        .frame(minHeight: 40)
        .background { StationLED(radius: 6) }
    }
}

/// 印のボタン。日本語と英語の、光る看板。押すと、明かりが強くなる。
struct StationMark: View {
    var name: String
    var label: String
    var count: Int
    var isPressed: Bool

    var body: some View {
        let ink: Color = Paper.named(name == "important" ? "onSign" : "onMark")
        VStack(spacing: 4) {
            ArtImage("mark." + name).frame(minWidth: 30, maxWidth: 72, minHeight: 30, maxHeight: 72)
            Text(label).font(Look.shared.font(25, relativeTo: .title2)).lineLimit(1).minimumScaleFactor(0.5)
            Text(english).font(.system(size: 13)).opacity(0.85)
        }
        .foregroundStyle(ink)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { panel }
        .overlay(alignment: .topTrailing) { badge.padding(13) }
        .scaleEffect(isPressed ? 0.975 : 1)
        .animation(.spring(duration: 0.2), value: isPressed)
    }

    private var panel: some View {
        let light = RadialGradient(colors: [.white.opacity(isPressed ? 0.5 : 0.24), .white.opacity(0)], center: UnitPoint(x: 0.5, y: 0.35), startRadius: 0, endRadius: isPressed ? 260 : 190)
        return RoundedRectangle(cornerRadius: 11).fill(LinearGradient(colors: [Paper.named("steelLight"), Paper.named("steelDark")], startPoint: .top, endPoint: .bottom))
            .overlay {
                RoundedRectangle(cornerRadius: 7.5).fill(Paper.named(name))
                    .overlay { RoundedRectangle(cornerRadius: 7.5).fill(light) }
                    .overlay { flash }
                    .padding(4)
            }
            .shadow(color: .black.opacity(isPressed ? 0.12 : 0.22), radius: isPressed ? 2 : 6, y: isPressed ? 1 : 4)
    }

    /// 印を付けた時に、1 度だけ光る
    private var flash: some View {
        RoundedRectangle(cornerRadius: 7.5).fill(Color.white)
            .phaseAnimator([0.0, 0.75], trigger: Look.shared.moves ? count : 0) { view, light in view.opacity(light) } animation: { light in light > 0 ? .easeOut(duration: 0.07) : .easeIn(duration: 0.5) }
    }

    @ViewBuilder private var badge: some View {
        if count > 0 {
            Text("\(count)").font(Look.shared.font(18)).monospacedDigit().foregroundStyle(Color.white).contentTransition(.numericText())
                .padding(.horizontal, 9)
                .frame(minWidth: 34, minHeight: 34)
                .background(Paper.named("dark"), in: .capsule)
                .overlay { Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 2) }
                .animation(.spring(duration: 0.3), value: count)
        }
    }

    private var english: String {
        switch name {
        case "important": "Important"
        case "exam": "Exam"
        case "homework": "Homework"
        default: "Unclear"
        }
    }
}

/// 授業の 50 分の路線。5 分ごとに駅があり、電車が今の所を走る。
struct StationRoute: View {
    var progress: Double?
    /// 電車にさわった回数
    @State private var hops = 0

    var body: some View {
        let now = min(max(progress ?? 0, 0), 1)
        GeometryReader { place in
            let left: CGFloat = 74, right = place.size.width - 74, y: CGFloat = 31, here = left + (right - left) * now
            Capsule().fill(Paper.named("line")).frame(width: right - left, height: 10).position(x: (left + right) / 2, y: y)
            Capsule().fill(Paper.named("steel")).frame(width: max(here - left, 10), height: 10).position(x: (left + here) / 2, y: y)
            ForEach(0..<11, id: \.self) { index in
                let x = left + (right - left) * CGFloat(index) / 10, isPast = Double(index) / 10 <= now, isEnd = index % 10 == 0
                StationDot(color: Paper.named(isPast ? "steelLight" : "faceW"), size: isEnd ? 25 : 19).position(x: x, y: y)
                Text(StationRoute.name(index)).font(Look.shared.font(14)).foregroundStyle(isPast ? Paper.faint : Paper.ink).position(x: x, y: 57)
            }
            train.position(x: here, y: y - 20.5)
        }
        .frame(height: 74)
        .background { Paper.card.shadow(color: .black.opacity(0.14), radius: 5, y: -2).ignoresSafeArea(edges: .bottom) }
        .accessibilityHidden(true)
    }

    private static func name(_ index: Int) -> String { index == 0 ? "始発" : index == 10 ? "終点" : String(index * 5) }

    /// さわると、汽笛の代わりに、ぴょんとはねる
    private var train: some View {
        ArtImage("train").frame(width: 116, height: 45.7)
            .contentShape(.rect)
            .onTapGesture { if Look.shared.moves { hops += 1 } }
            .keyframeAnimator(initialValue: 0.0, trigger: hops) { train, lift in
                train.offset(y: -lift)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(13.0, duration: 0.16)
                    SpringKeyframe(0.0, duration: 0.5, spring: .bouncy)
                }
            }
    }
}
