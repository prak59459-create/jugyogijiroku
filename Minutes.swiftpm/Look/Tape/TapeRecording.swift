import MinutesArt
import SwiftUI

/// カセットの録音の画面。左に、メーターとカセットの入ったデッキ。右に、色の付いた大きなボタン。
struct TapeRecording<Header: View, Clock: View, Note: View, Live: View, Marks: View, Tools: View, Stops: View>: View {
    var frame: RecordingFrame<Header, Clock, Note, Live, Marks, Tools, Stops>

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) { frame.header }.environment(\.lookIsBare, true).frame(minHeight: 50)
            if frame.isWide { wide } else { tall }
        }
        .padding(.horizontal, 28).padding(.top, 12).padding(.bottom, 24)
    }

    private var wide: some View {
        let right = max(400, (frame.size.width * 0.44).rounded()), left = frame.size.width - 56 - 28 - right
        let high = min(left * TapeDeckSize.wide.height / TapeDeckSize.wide.width, frame.size.height - 320)
        return HStack(spacing: 28) {
            VStack(spacing: 12) {
                frame.clock.frame(height: high)
                note
                frame.live.frame(maxHeight: .infinity)
            }
            controls.frame(width: right)
        }
    }

    private var tall: some View {
        let low = (frame.size.height * 0.38).rounded(), wide = frame.size.width - 56
        let high = min(wide * TapeDeckSize.tall.height / TapeDeckSize.tall.width, frame.size.height - low - 330)
        return VStack(spacing: 14) {
            frame.clock.frame(height: high)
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

/// 録音中のデッキ。横長の時と縦長の時で、並べ方を変える。
struct TapeDeck<Counter: View>: View {
    var text: String
    var level: Double
    var isRunning: Bool
    @ViewBuilder var counter: (CGSize) -> Counter
    @Environment(\.lookCourse) private var course

    var body: some View {
        GeometryReader { place in
            let size = place.size, isTall = size.width / max(size.height, 1) > 1.5, base = isTall ? TapeDeckSize.tall : TapeDeckSize.wide
            let zoom = min(size.width / base.width, size.height / base.height)
            ZStack {
                TapePanel(radius: 15)
                Group { if isTall { tall } else { wide } }
                    .frame(width: base.width, height: base.height)
                    .scaleEffect(zoom)
                    .frame(width: size.width, height: size.height)
            }
        }
    }

    private var wide: some View {
        ZStack(alignment: .topLeading) {
            meter(.average).frame(width: 268).offset(x: 24, y: 24)
            meter(.peak).frame(width: 268).offset(x: 304, y: 24)
            cassette.frame(width: 336).offset(x: 24, y: 188)
            VStack(spacing: 12) {
                counterBox(CGSize(width: 40, height: 62))
                TapeGrille().frame(width: 196, height: 72)
            }
            .frame(width: 196).offset(x: 376, y: 192)
            tape.frame(width: 548).offset(x: 24, y: 416)
        }
        .frame(width: TapeDeckSize.wide.width, height: TapeDeckSize.wide.height, alignment: .topLeading)
    }

    private var tall: some View {
        ZStack(alignment: .topLeading) {
            cassette.frame(width: 400).offset(x: 24, y: 24)
            counterBox(CGSize(width: 48, height: 62)).frame(width: 292).offset(x: 448, y: 24)
            meter(.average).frame(width: 250).offset(x: 469, y: 140)
            tape.frame(width: 716).offset(x: 24, y: 292)
        }
        .frame(width: TapeDeckSize.tall.width, height: TapeDeckSize.tall.height, alignment: .topLeading)
    }

    @ViewBuilder private func meter(_ kind: NeedleMeter.Kind) -> some View {
        let picture = NeedleMeter(kind: kind, level: level, isRunning: isRunning)
        if kind == .average {
            picture.accessibilityElement(children: .ignore).accessibilityLabel("音の大きさ").accessibilityValue("\(Int(level * 100))%")
        } else {
            picture.accessibilityHidden(true)
        }
    }

    private var cassette: some View {
        Cassette(title: course.title.isEmpty ? "授業" : course.title, side: "A", length: "C-\(course.minutes)", done: course.progress ?? share, isRunning: isRunning)
            .accessibilityHidden(true)
    }

    private var tape: some View { TapeCourse(progress: course.progress, points: course.points, minutes: course.minutes) }

    private func counterBox(_ size: CGSize) -> some View {
        let isLong = text.count > 5
        return VStack(spacing: 7) {
            Text("TAPE COUNTER").font(Look.shared.wide(9)).kerning(1.6).foregroundStyle(Paper.named("dial")).accessibilityHidden(true)
            counter(isLong ? CGSize(width: size.width * 0.66, height: size.height * 0.72) : size)
        }
        .dynamicTypeSize(.large)
        .padding(.top, 10).padding(.bottom, 13)
        .frame(maxWidth: .infinity)
        .background { KeySlot(radius: 8) }
    }

    /// 時間割にない授業は、時計の字から、50 分のうちのどこかを出す
    private var share: Double {
        let seconds = text.split(separator: Character(":")).reduce(0) { $0 * 60 + (Int($1) ?? 0) }
        return min(Double(seconds) / Double(max(course.minutes, 1) * 60), 1)
    }
}

/// デッキの元の大きさ。画面に合わせて、全体を拡大する。
enum TapeDeckSize {
    static let wide = CGSize(width: 596, height: 478)
    static let tall = CGSize(width: 764, height: 354)
}

/// 印のボタン。色の付いた大きなキーが、深く沈む。
struct TapeMark: View {
    var name: String
    var label: String
    var count: Int
    var isPressed: Bool

    var body: some View {
        let ink: Color = Paper.named(name == "important" ? "onStar" : "onBadge"), depth: CGFloat = 9
        VStack(spacing: 8) {
            ArtImage("mark." + name).frame(minWidth: 30, maxWidth: 84, minHeight: 30, maxHeight: 84)
            Text(label).font(Look.shared.pop(23, relativeTo: .title2)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.5)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { number.padding(12) }
        .modifier(OnKey(depth: depth, isDown: isPressed))
        .background { KeyCap(color: Paper.named(name), radius: 13, depth: depth, isDown: isPressed).overlay { flash.padding(.bottom, depth) } }
        .animation(isPressed ? .easeOut(duration: 0.05) : .spring(duration: 0.3, bounce: 0.5), value: isPressed)
    }

    /// 印を付けた時に、キーの中のランプが 1 度光る
    private var flash: some View {
        RoundedRectangle(cornerRadius: 13).fill(RadialGradient(colors: [.white.opacity(0.95), .white.opacity(0)], center: .center, startRadius: 0, endRadius: 170))
            .phaseAnimator([0.0, 1.0], trigger: Look.shared.moves ? count : 0) { view, light in view.opacity(light) } animation: { light in light > 0 ? .easeOut(duration: 0.06) : .easeIn(duration: 0.55) }
    }

    @ViewBuilder private var number: some View {
        if count > 0 {
            Text("\(count)").font(Look.shared.wide(16)).monospacedDigit().foregroundStyle(Paper.named("lampOn")).contentTransition(.numericText())
                .padding(.horizontal, 8).frame(minWidth: 31, minHeight: 31)
                .background(Paper.named("deckDark"), in: .capsule)
                .animation(.spring(duration: 0.3), value: count)
        }
    }
}
