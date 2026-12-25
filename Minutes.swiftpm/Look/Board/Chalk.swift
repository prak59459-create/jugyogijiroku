import SwiftUI

/// チョークの線 1 本
struct ChalkStroke {
    var path: Path
    var color: Color
    var width: CGFloat = 2.4
}

/// チョークの線をまとめて描く。まわりに散る粉と、しっかり乗った所の 2 回に分けて描く。
/// 描いた後は 1 枚の絵になるので、送って見ている間も重くならない。
struct Chalk: View, Animatable {
    /// どこまで書いたか（0 から 1）
    var progress: Double = 1
    var strokes: (CGRect) -> [ChalkStroke]

    /// 線が枠から少しはみ出してもよい幅
    static let margin: CGFloat = 12

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let light = Tiles.image("chalk-light").map { Image(decorative: $0, scale: 2) }
        let dense = Tiles.image("chalk").map { Image(decorative: $0, scale: 2) }
        let progress = self.progress, strokes = self.strokes
        Canvas { context, size in
            let whole = CGRect(origin: .zero, size: size)
            let lines = Chalk.written(strokes(whole.insetBy(dx: Chalk.margin, dy: Chalk.margin)), progress)
            Chalk.draw(lines, in: context, whole, grow: 1.35, grain: light)
            Chalk.draw(lines, in: context, whole, grow: 0.96, grain: dense)
        }
        .padding(-Chalk.margin)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func draw(_ lines: [ChalkStroke], in context: GraphicsContext, _ whole: CGRect, grow: CGFloat, grain: Image?) {
        context.drawLayer { layer in
            for line in lines { layer.stroke(line.path, with: .color(line.color), style: StrokeStyle(lineWidth: line.width * grow, lineCap: .round, lineJoin: .round)) }
            guard let grain else { return }
            layer.blendMode = .destinationIn
            layer.fill(Path(whole), with: .tiledImage(grain))
        }
    }

    /// 書いた所までの線
    private static func written(_ lines: [ChalkStroke], _ progress: Double) -> [ChalkStroke] {
        guard progress < 1 else { return lines }
        let place = progress * Double(lines.count)
        return lines.enumerated().compactMap { index, line in
            let part = min(max(place - Double(index), 0), 1)
            guard part > 0 else { return nil }
            var line = line
            line.path = line.path.trimmedPath(from: 0, to: part)
            return line
        }
    }
}

/// 出てきた時に、チョークで書いていく
struct ChalkWriting: View {
    var seconds: Double = 0.45
    var delay: Double = 0
    var strokes: (CGRect) -> [ChalkStroke]
    @State private var isWritten = false

    var body: some View {
        let moves = Look.shared.moves
        Chalk(progress: isWritten || !moves ? 1 : 0, strokes: strokes)
            .onAppear {
                guard moves else { return isWritten = true }
                withAnimation(.timingCurve(0.45, 0.05, 0.35, 1, duration: seconds).delay(delay)) { isWritten = true }
            }
    }
}

extension View {
    /// 字に、チョークのかすれを付ける。読めなくならないように、かすれた所もうすく残す。
    func chalked() -> some View {
        padding(4).mask { Grain(name: "chalk").overlay(Color.black.opacity(0.5)) }.padding(-4)
    }

    /// チョークで引いた四角で囲む
    func chalkBox(_ color: Color, width: CGFloat = 2.2, seed: Int) -> some View {
        background { Chalk { rect in Rough.box(rect, seed).map { ChalkStroke(path: $0, color: color, width: width) } } }
    }

    /// チョークの丸で囲む。出てきた時に書く。
    func chalkLoop(_ color: Color, width: CGFloat = 3, seed: Int, seconds: Double = 0.4) -> some View {
        background { ChalkWriting(seconds: seconds) { [ChalkStroke(path: Rough.loop($0, seed), color: color, width: width)] } }
    }
}

/// 縦書きの字。漢字の数字と、かなだけを書く。
struct VerticalText: View {
    var text: String
    var size: CGFloat
    var spacing: CGFloat = 2

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(Array(text.enumerated()), id: \.offset) { item in
                Text(String(item.element)).font(Look.shared.font(size)).fixedSize()
            }
        }
    }
}
