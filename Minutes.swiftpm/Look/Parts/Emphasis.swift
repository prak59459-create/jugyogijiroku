import MinutesArt
import SwiftUI

/// 議事録の 1 行。太字にした言葉を、デザインごとの筆記具で目立たせる。
public struct LookLine: View {
    var text: AttributedString
    @State private var progress: Double = 0

    public init(_ text: AttributedString) { self.text = text }

    public var body: some View {
        if LookLine.hasMark(text) {
            // なぞって選べる文字には TextRenderer が効かないので、印は、後ろに重ねた同じ文に描く
            LookLine.inked(text)
                .background(alignment: .topLeading) { marks.textSelection(.disabled).accessibilityHidden(true) }
                .onAppear { withAnimation(.easeOut(duration: 0.7).delay(0.25)) { progress = 1 } }
        } else {
            Text(text)
        }
    }

    private var marks: some View {
        let look = Look.shared, grain = Tiles.image("chalk").map { Image(decorative: $0, scale: 2) }
        return LookLine.marked(text).textRenderer(MarkRenderer(design: look.design, color: look.markColor, progress: look.moves ? progress : 1, grain: grain))
    }

    private static func isStrong(_ intent: InlinePresentationIntent?) -> Bool { intent?.contains(.stronglyEmphasized) == true }

    private static func hasMark(_ text: AttributedString) -> Bool { text.runs.contains { isStrong($0.inlinePresentationIntent) } }

    /// 太字の所の、字の色を替える
    private static func inked(_ text: AttributedString) -> Text {
        guard let ink = Look.shared.markInk else { return Text(text) }
        var text = text
        for range in text.runs.filter({ isStrong($0.inlinePresentationIntent) }).map(\.range) { text[range][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = ink }
        return Text(text)
    }

    /// 太字の所に、目印を付ける。目印は MarkRenderer が見る。
    private static func marked(_ text: AttributedString) -> Text {
        var result: Text?
        for run in text.runs {
            let piece = Text(AttributedString(text[run.range]))
            let part: Text = isStrong(run.inlinePresentationIntent) ? piece.customAttribute(MarkedWord()) : piece
            result = result.map { Text("\($0)\(part)") } ?? part
        }
        return result ?? Text(text)
    }
}

extension Look {
    /// 太字の言葉の、字の色。変えないなら nil。
    fileprivate var markInk: Color? {
        switch design {
        case .note: nil
        case .station: Color(cgColor: palette.cg("onSign"))
        case .tape: Color(cgColor: palette.cg("onLabel"))
        case .ink: nil
        case .board, .stars: Paper.accent
        }
    }

    /// 太字の言葉に付ける印の色
    fileprivate var markColor: Color {
        switch design {
        case .note: Paper.named("hlY")
        case .station: Paper.named("sign")
        case .tape: Paper.named("label")
        case .ink: Paper.record
        case .board, .stars: Paper.accent
        }
    }
}

/// 目立たせる言葉の目印
private struct MarkedWord: TextAttribute {}

/// 目印の付いた言葉の所に、マーカーやチョークの線だけを描く。字は、前に重ねた文が見せる。
private struct MarkRenderer: TextRenderer {
    var design: Design
    var color: Color
    /// 線をどこまで引いたか
    var progress: Double
    var grain: Image?

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var displayPadding: EdgeInsets { EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for (index, box) in words(line).enumerated() { mark(box, index, in: context) }
            if design == .ink { dots(line, in: context) }
        }
    }

    /// 続いている目印を、1 つの枠にまとめる
    private func words(_ line: Text.Layout.Line) -> [CGRect] {
        var boxes: [CGRect] = []
        var isOpen = false
        for run in line {
            guard run[MarkedWord.self] != nil else {
                isOpen = false
                continue
            }
            let box = run.typographicBounds.rect
            if isOpen, let last = boxes.last { boxes[boxes.count - 1] = last.union(box) } else { boxes.append(box) }
            isOpen = true
        }
        return boxes
    }

    private func mark(_ box: CGRect, _ index: Int, in context: GraphicsContext) {
        let seed = Int(box.minX) + index * 7
        switch design {
        case .note:
            // 字の下の方に、少し傾けて引く
            let height = box.height * 0.46, y = box.maxY - height * 0.52
            let start = CGPoint(x: box.minX - 1, y: y + 0.8), end = CGPoint(x: box.maxX + 1, y: y - 0.8)
            let line = Rough.line(start, end, seed).trimmedPath(from: 0, to: progress)
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: height, lineCap: .butt))
            let tip = line.boundingRect
            guard progress > 0, tip.width > 4 else { return }
            context.fill(Path(roundedRect: CGRect(x: tip.minX - 2.5, y: y - height * 0.42, width: 6, height: height * 0.9), cornerRadius: 2.6), with: .color(color))
        case .board:
            let y = box.maxY + 0.5
            let line = Rough.line(CGPoint(x: box.minX - 1, y: y), CGPoint(x: box.maxX + 2, y: y - 0.6), seed).trimmedPath(from: 0, to: progress)
            context.drawLayer { layer in
                layer.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                guard let grain else { return }
                layer.blendMode = .destinationIn
                layer.fill(Path(box.insetBy(dx: -8, dy: -8)), with: .tiledImage(grain))
            }
        case .station:
            let back = CGRect(x: box.minX - 3, y: box.minY + 0.5, width: (box.width + 6) * progress, height: box.height - 1)
            context.fill(Path(roundedRect: back, cornerRadius: 2.5), with: .color(color))
        case .stars:
            // 点線の先に、小さな星
            let y = box.maxY + 1, end = box.minX + box.width * progress
            var line = Path()
            line.move(to: CGPoint(x: box.minX, y: y))
            line.addLine(to: CGPoint(x: end, y: y))
            context.stroke(line, with: .color(color.opacity(0.8)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [0.5, 3.4]))
            context.fill(MarkRenderer.star(CGPoint(x: end + 1, y: y), 4.2), with: .color(color))
        case .tape:
            // 文字を打ち出したラベル
            let back = CGRect(x: box.minX - 1.5, y: box.minY - 0.5, width: (box.width + 3) * progress, height: box.height + 1)
            context.fill(Path(roundedRect: back, cornerRadius: 1.5), with: .color(color))
            context.fill(Path(CGRect(x: back.minX, y: back.minY + 1, width: back.width, height: 1)), with: .color(.white.opacity(0.28)))
            context.fill(Path(CGRect(x: back.minX, y: back.maxY - 1.6, width: back.width, height: 1.6)), with: .color(.black.opacity(0.22)))
        case .ink: break
        }
    }

    /// 1 字ずつ、上に朱の点を打つ
    private func dots(_ line: Text.Layout.Line, in context: GraphicsContext) {
        let letters: [CGRect] = line.filter { $0[MarkedWord.self] != nil }.flatMap { run in run.map { $0.typographicBounds.rect } }
        for (index, box) in letters.enumerated() where Double(index) < progress * Double(letters.count) + 0.001 {
            var dot = Path()
            let x = box.midX, y = box.minY - 1.5
            dot.move(to: CGPoint(x: x - 1.6, y: y - 2.4))
            dot.addQuadCurve(to: CGPoint(x: x + 1.7, y: y + 1.9), control: CGPoint(x: x + 2.6, y: y - 1.4))
            dot.addQuadCurve(to: CGPoint(x: x - 1.6, y: y - 2.4), control: CGPoint(x: x - 1.1, y: y + 0.6))
            context.fill(dot, with: .color(color))
        }
    }

    /// 4 つの角の星
    private static func star(_ center: CGPoint, _ size: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: center.x, y: center.y - size))
        let ends: [CGPoint] = [
            CGPoint(x: center.x + size, y: center.y), CGPoint(x: center.x, y: center.y + size),
            CGPoint(x: center.x - size, y: center.y), CGPoint(x: center.x, y: center.y - size),
        ]
        for end in ends { path.addQuadCurve(to: end, control: center) }
        return path
    }
}
