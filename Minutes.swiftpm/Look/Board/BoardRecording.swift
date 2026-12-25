import SwiftUI

/// チョークで書く時計。変わった数字だけを書き直す。
struct BoardClock: View {
    var text: String

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(text.enumerated()), id: \.offset) { item in
                BoardDigit(letter: String(item.element))
            }
        }
    }
}

private struct BoardDigit: View {
    var letter: String
    @State private var turn = 0

    var body: some View {
        let isColon = letter == ":"
        ArtView(isColon ? "digit.colon" : "digit." + letter, turn: turn)
            .frame(width: isColon ? 46 : 74, height: 128)
            .onChange(of: letter) { turn += 1 }
    }
}

/// 赤いチョークで塗った丸と、「録音中」
struct BoardLamp: View {
    var text: String
    var isRunning: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isRunning { ArtView("recDot").frame(width: 38, height: 38) }
            Text(text).font(Look.shared.font(22, relativeTo: .title3)).foregroundStyle(isRunning ? Paper.record : Paper.faint)
        }
    }
}

/// 声の波を、左から右へ書いていく。端まで来たら、拭いて書き直す。
struct BoardWave: View {
    var level: Double
    var isRunning: Bool
    @State private var writer = WaveWriter()

    var body: some View {
        let moves = Look.shared.moves
        GeometryReader { place in
            let width = place.size.width
            Chalk { rect in writer.strokes(rect) }
                .overlay(alignment: .topLeading) { if moves { stick(place.size) } }
                .task(id: isRunning && moves) {
                    guard isRunning, moves else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(110))
                        writer.add(width: width)
                    }
                }
        }
        .frame(height: 116)
        .onChange(of: level, initial: true) { writer.level = level }
        .onChange(of: moves, initial: true) { if !moves { writer.rest() } }
    }

    private func stick(_ size: CGSize) -> some View {
        let tip = writer.tip(CGRect(origin: .zero, size: size))
        return ArtImage("chalkTip").frame(width: 48, height: 48).position(x: tip.x + 21, y: tip.y - 21)
    }
}

/// 書いている波
@MainActor @Observable
private final class WaveWriter {
    @ObservationIgnored var level: Double = 0
    private var samples: [Double] = []
    /// 拭いている途中の、前の波
    private var past: [Double] = []
    private var fade: Double = 0
    private static let step: CGFloat = 9

    func add(width: CGFloat) {
        // 小さい声でも、少しは動いて見えるようにする
        samples.append(0.06 + 0.94 * min(max(level, 0), 1) * Double.random(in: 0.72...1))
        if fade > 0 { fade = max(0, fade - 0.12) }
        if CGFloat(samples.count) * WaveWriter.step > width - 60 {
            past = samples
            fade = 1
            samples = []
        }
    }

    /// 動きを止めている時は、形だけを見せる
    func rest() { if samples.isEmpty { samples = (0..<24).map { 0.25 + 0.2 * sin(Double($0)) } } }

    func tip(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.minX + 4 + CGFloat(samples.count) * WaveWriter.step, y: rect.midY) }

    func strokes(_ rect: CGRect) -> [ChalkStroke] {
        var lines: [ChalkStroke] = []
        if fade > 0 { lines.append(ChalkStroke(path: wave(past, rect), color: Paper.ink.opacity(fade * 0.5), width: 3.8)) }
        lines.append(ChalkStroke(path: wave(samples, rect), color: Paper.ink, width: 3.8))
        return lines
    }

    private func wave(_ samples: [Double], _ rect: CGRect) -> Path {
        var path = Path(), x = rect.minX + 4
        path.move(to: CGPoint(x: x, y: rect.midY))
        for (index, sample) in samples.enumerated() {
            let height = rect.height * 0.92 * sample * (index % 2 == 0 ? 1 : -1)
            path.addQuadCurve(to: CGPoint(x: x + WaveWriter.step, y: rect.midY), control: CGPoint(x: x + WaveWriter.step / 2, y: rect.midY - height))
            x += WaveWriter.step
        }
        return path
    }
}

/// 印のボタン。数は「正」の字で書く。
struct BoardMark: View {
    var name: String
    var label: String
    var count: Int
    var isPressed: Bool

    var body: some View {
        let color: Color = BoardMark.color(name)
        VStack(spacing: 6) {
            ArtImage("mark." + name).frame(minWidth: 30, maxWidth: 74, minHeight: 30, maxHeight: 74)
            Text(label).font(Look.shared.font(28, relativeTo: .title2)).lineLimit(1).minimumScaleFactor(0.5).chalked()
            BoardTally(count: count).frame(height: 34)
        }
        .foregroundStyle(color)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Chalk { BoardMark.hatch($0, color) }.opacity(isPressed ? 0.42 : 0.14) }
        .chalkBox(color, width: 3.4, seed: label.count + 90)
        .scaleEffect(isPressed ? 0.97 : 1)
        .animation(.spring(duration: 0.2), value: isPressed)
    }

    static func color(_ name: String) -> Color {
        switch name {
        case "important": Paper.named("yellow")
        case "exam": Paper.named("red")
        case "homework": Paper.named("blue")
        default: Paper.named("purple")
        }
    }

    /// ななめに塗った線
    private static func hatch(_ rect: CGRect, _ color: Color) -> [ChalkStroke] {
        var lines: [ChalkStroke] = [], x = rect.minX - rect.height + 12
        while x < rect.maxX - 8 {
            let from = CGPoint(x: max(x, rect.minX) + 5, y: min(rect.maxY, rect.maxY + x - rect.minX) - 6)
            let to = CGPoint(x: min(x + rect.height, rect.maxX) - 5, y: max(rect.minY, rect.minY + x + rect.height - rect.maxX) + 6)
            lines.append(ChalkStroke(path: Rough.line(from, to, Int(x) &+ 9), color: color, width: 7))
            x += 15
        }
        return lines
    }
}

/// 数を「正」の字で書く。多い時は数字にする。
struct BoardTally: View {
    var count: Int

    var body: some View {
        if count > 20 {
            Text(String(count)).font(Look.shared.font(26)).foregroundStyle(Paper.ink)
        } else if count > 0 {
            HStack(spacing: 8) {
                ForEach(0..<(count + 4) / 5, id: \.self) { index in
                    let part = min(count - index * 5, 5)
                    ArtView("tally.\(part)", turn: part).frame(width: 32, height: 33)
                }
            }
        }
    }
}
