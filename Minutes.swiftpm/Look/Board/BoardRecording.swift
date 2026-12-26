import MinutesArt
import SwiftUI

/// 声の波を、左から右へ書いていく。端まで来たら、拭いて書き直す。
struct BoardWave: View {
    var level: Double
    var isRunning: Bool
    private static let step: CGFloat = 9

    var body: some View {
        VoiceView(level: level, isRunning: isRunning, step: BoardWave.step, spare: 60) { trail, size in
            Chalk { rect in BoardWave.strokes(trail, rect) }
                .overlay(alignment: .topLeading) { if Look.shared.moves { stick(trail.samples.count, size) } }
        }
        .frame(height: 116)
    }

    private func stick(_ count: Int, _ size: CGSize) -> some View {
        ArtImage("chalkTip").frame(width: 48, height: 48).position(x: 4 + CGFloat(count) * BoardWave.step + 21, y: size.height / 2 - 21)
    }

    private static func strokes(_ trail: VoiceTrail, _ rect: CGRect) -> [ChalkStroke] {
        let place = rect.offsetBy(dx: 4, dy: 0)
        var lines: [ChalkStroke] = []
        if trail.fade > 0 { lines.append(ChalkStroke(path: VoiceTrail.wave(trail.past, place, step: step), color: Paper.ink.opacity(trail.fade * 0.5), width: 3.8)) }
        lines.append(ChalkStroke(path: VoiceTrail.wave(trail.samples, place, step: step), color: Paper.ink, width: 3.8))
        return lines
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
