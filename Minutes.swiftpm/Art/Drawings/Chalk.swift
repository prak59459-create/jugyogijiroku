import SwiftUI

/// チョークの線 1 本
public struct ChalkStroke: Sendable {
    var path: Path
    var color: Color
    var width: CGFloat

    public init(path: Path, color: Color, width: CGFloat = 2.4) {
        self.path = path
        self.color = color
        self.width = width
    }
}

/// チョークの線をまとめて描く。まわりに散る粉と、しっかり乗った所の 2 回に分けて描く。
/// 描いた後は 1 枚の絵になるので、送って見ている間も重くならない。
public struct Chalk: View, Animatable {
    /// どこまで書いたか（0 から 1）
    var progress: Double
    var strokes: (CGRect) -> [ChalkStroke]

    public init(progress: Double = 1, strokes: @escaping (CGRect) -> [ChalkStroke]) {
        self.progress = progress
        self.strokes = strokes
    }

    /// 線が枠から少しはみ出してもよい幅
    static let margin: CGFloat = 12

    public var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    public var body: some View {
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
public struct ChalkWriting: View {
    var seconds: Double
    var delay: Double
    var strokes: (CGRect) -> [ChalkStroke]
    @State private var isWritten = false

    public init(seconds: Double = 0.45, delay: Double = 0, strokes: @escaping (CGRect) -> [ChalkStroke]) {
        self.seconds = seconds
        self.delay = delay
        self.strokes = strokes
    }

    public var body: some View {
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
    public func chalked() -> some View {
        padding(4).mask { Grain(name: "chalk").overlay(Color.black.opacity(0.5)) }.padding(-4)
    }

    /// チョークで引いた四角で囲む
    public func chalkBox(_ color: Color, width: CGFloat = 2.2, seed: Int) -> some View {
        background { Chalk { rect in Rough.box(rect, seed).map { ChalkStroke(path: $0, color: color, width: width) } } }
    }
}

/// 縦書きの字。漢字の数字と、かなだけを書く。
public struct VerticalText: View {
    var text: String
    var size: CGFloat
    var spacing: CGFloat

    public init(text: String, size: CGFloat, spacing: CGFloat = 2) {
        self.text = text
        self.size = size
        self.spacing = spacing
    }

    public var body: some View {
        VStack(spacing: spacing) {
            ForEach(Array(text.enumerated()), id: \.offset) { item in
                Text(String(item.element)).font(Look.shared.font(size)).fixedSize()
            }
        }
    }
}
