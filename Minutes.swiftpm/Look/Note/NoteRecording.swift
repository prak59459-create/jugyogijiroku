import SwiftUI

/// 声の波を、万年筆が五線の上に書いていく
struct NoteWave: View {
    var level: Double
    var isRunning: Bool
    private static let step: CGFloat = 8

    var body: some View {
        VoiceView(level: level, isRunning: isRunning, step: NoteWave.step, spare: 150) { trail, size in
            Canvas { context, size in
                let whole = CGRect(origin: .zero, size: size)
                for index in 0..<5 {
                    let y = 1 + (size.height - 2) * CGFloat(index) / 4
                    context.fill(Path(CGRect(x: 0, y: y - 0.7, width: size.width, height: 1.4)), with: .color(Paper.rule.opacity(index == 2 ? 1 : 0.7)))
                }
                let pen = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
                if trail.fade > 0 { context.stroke(VoiceTrail.wave(trail.past, whole, step: NoteWave.step), with: .color(Paper.accent.opacity(trail.fade * 0.4)), style: pen) }
                context.stroke(VoiceTrail.wave(trail.samples, whole, step: NoteWave.step), with: .color(Paper.accent), style: pen)
            }
            .overlay(alignment: .topLeading) {
                ArtImage("penTip").frame(width: 175, height: 138)
                    .offset(x: CGFloat(trail.samples.count) * NoteWave.step - 3.7, y: size.height / 2 - 3.7)
                    .animation(Look.shared.moves ? .linear(duration: 0.11) : nil, value: trail.samples.count)
            }
        }
        .frame(height: 104)
        .zIndex(1)
    }
}

/// 印のボタン。付せんの束。数は、上にはる小さな付せんの数。
struct NoteMark: View {
    var name: String
    var label: String
    var count: Int
    var isPressed: Bool

    var body: some View {
        VStack(spacing: 6) {
            ArtImage("mark." + name).frame(minWidth: 30, maxWidth: 84, minHeight: 30, maxHeight: 84)
            Text(label).font(Look.shared.font(27, relativeTo: .title2)).foregroundStyle(Paper.ink).lineLimit(1).minimumScaleFactor(0.5)
        }
        .padding(.top, 20).padding([.horizontal, .bottom], 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Sticky(color: Paper.named(back)).rotationEffect(.degrees(turn + 1.6)).offset(x: 3, y: 4).opacity(0.75)
                Sticky(color: Paper.named(back)).rotationEffect(.degrees(turn))
            }
        }
        .overlay(alignment: .topLeading) { flags.padding(.leading, 18).offset(y: -7) }
        .scaleEffect(isPressed ? 0.96 : 1)
        .animation(.spring(duration: 0.2), value: isPressed)
        .animation(.spring(duration: 0.35, bounce: 0.4), value: count)
    }

    private var flags: some View {
        HStack(spacing: 5) {
            ForEach(0..<min(count, 7), id: \.self) { _ in
                RibbonFlag(notch: 6, isHanging: true).fill(Paper.named(front))
                    .frame(width: 15, height: 38)
                    .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
                    .transition(.offset(y: -26).combined(with: .opacity))
            }
            if count > 7 { Text("\(count)").font(Look.shared.font(22)).monospacedDigit().foregroundStyle(Paper.ink).padding(.leading, 4).padding(.top, 14) }
        }
    }

    private var back: String {
        switch name {
        case "important": "hlY"
        case "exam": "hlP"
        case "homework": "hlB"
        default: "hlV"
        }
    }

    private var front: String {
        switch name {
        case "important": "yellow"
        case "exam": "red"
        case "homework": "blue"
        default: "purple"
        }
    }

    private var turn: Double {
        switch name {
        case "important": -0.8
        case "exam": 0.6
        case "homework": 0.5
        default: -0.6
        }
    }
}

/// 50 分の定規。てんとう虫が、授業の進んだ所を歩く。触ると飛ぶ。
struct NoteRuler: View {
    var progress: Double?
    @State private var flies = false

    var body: some View {
        let ink = Paper.named("rulerInk"), light = LinearGradient(colors: [Paper.named("rulerLight"), Paper.named("ruler"), Paper.named("rulerDark")], startPoint: .top, endPoint: .bottom)
        RoundedRectangle(cornerRadius: 4).fill(light)
            .overlay { NoteScale(ink: ink) }
            .overlay(alignment: .bottomTrailing) { Circle().fill(Color.black.opacity(0.3)).frame(width: 8, height: 8).padding(5) }
            .frame(height: 46)
            .shadow(color: .black.opacity(0.28), radius: 4, y: 3)
            .overlay {
                GeometryReader { place in
                    let x = NoteScale.edge + (place.size.width - NoteScale.edge * 2) * min(max(progress ?? 0, 0), 1)
                    beetle.position(x: x, y: flies ? -260 : -9)
                }
            }
            .accessibilityHidden(true)
    }

    private var beetle: some View {
        ArtView(flies ? "ladybugFly" : "ladybug").frame(width: flies ? 80 : 40, height: flies ? 80 : 40)
            .rotationEffect(.degrees(flies ? -70 : 0))
            .contentShape(.circle)
            .onTapGesture {
                guard Look.shared.moves, !flies else { return }
                withAnimation(.easeIn(duration: 0.9)) { flies = true }
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation(.easeOut(duration: 0.9)) { flies = false }
                }
            }
    }
}

/// 定規の目盛り。1 分ごとに短く、5 分ごとに長く。
private struct NoteScale: View {
    static let edge: CGFloat = 24
    var ink: Color

    var body: some View {
        let numbers = Font.system(size: 13, weight: .medium, design: .rounded)
        Canvas { context, size in
            let width = size.width - NoteScale.edge * 2
            for minute in 0...50 {
                let x = NoteScale.edge + width * CGFloat(minute) / 50, isLong = minute % 5 == 0
                context.fill(Path(CGRect(x: x - 0.6, y: 0, width: 1.2, height: isLong ? 20 : 11)), with: .color(ink))
                if isLong { context.draw(Text(String(minute)).font(numbers).foregroundStyle(ink), at: CGPoint(x: x, y: 32)) }
            }
        }
    }
}
