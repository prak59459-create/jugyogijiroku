import MinutesArt
import SwiftUI

/// 一覧の見出し。色のチョークで点を打ってから書く。
struct BoardCaption: View {
    var text: String

    var body: some View {
        HStack(spacing: 8) {
            Chalk { rect in [ChalkStroke(path: Rough.line(CGPoint(x: rect.midX, y: rect.minY + 2), CGPoint(x: rect.midX - 1, y: rect.maxY - 2), text.count + 5), color: Paper.named(HeadingColor.name(text)), width: 6)] }
                .frame(width: 6, height: 20)
            Text(text).font(Look.shared.font(18, relativeTo: .subheadline)).foregroundStyle(Paper.ink).chalked()
        }
        .padding(.bottom, 2)
    }
}

/// 一覧の 1 行。下にチョークで線を引く。選んだ行は、薄く塗る。
struct BoardRow: View {
    var isSelected: Bool
    /// 線の形が、どの行も同じにならないようにする
    @State private var seed = Int.random(in: 1...900)

    var body: some View {
        ZStack(alignment: .bottom) {
            if isSelected {
                Paper.accent.opacity(0.24).mask { Grain(name: "chalk") }
                    .overlay(alignment: .leading) { Paper.accent.frame(width: 5).mask { Grain(name: "chalk").overlay(Color.black.opacity(0.6)) } }
            }
            // まとまりの最後の行は、角の丸みで線の端が切れるので、どの行も少し内側に引く
            BoardRule(seed: seed).opacity(0.6).padding(.horizontal, 16)
        }
    }
}

/// スイッチ。チョークで囲み、入れると黄色で塗る。
struct BoardSwitch: View {
    var isOn: Bool

    var body: some View {
        let color: Color = isOn ? Paper.accent : Paper.faint
        Chalk { rect in [ChalkStroke(path: Rough.loop(rect.insetBy(dx: 2, dy: 3), 31), color: color, width: 2.4)] }
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(color).mask { Grain(name: "chalk").overlay(Color.black.opacity(0.72)) }
                    .frame(width: 19, height: 19)
                    .padding(.horizontal, 8)
            }
    }
}

/// 再生の線。聞いた所を、黄色のチョークで太くなぞる。
struct BoardSlider: View {
    var ratio: Double
    var width: CGFloat
    var isHeld: Bool

    var body: some View {
        let here = width * ratio, stick: CGFloat = isHeld ? 52 : 44
        ZStack(alignment: .leading) {
            Chalk { rect in
                let start = CGPoint(x: rect.minX, y: rect.midY), end = CGPoint(x: rect.maxX, y: rect.midY)
                return [
                    ChalkStroke(path: Rough.line(start, end, 28), color: Paper.faint, width: 2.2),
                    ChalkStroke(path: Rough.line(start, CGPoint(x: rect.minX + max(here, 1), y: rect.midY), 29), color: Paper.accent, width: 6.5),
                ]
            }
            .frame(height: 14)
            // 絵の中のチョークの先は、左下の角にある
            ArtImage("chalkTip").frame(width: stick, height: stick).offset(x: here - 1, y: -stick / 2 + 1)
        }
    }
}
