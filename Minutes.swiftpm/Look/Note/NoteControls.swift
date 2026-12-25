import MinutesArt
import SwiftUI

/// 一覧の見出し。短い蛍光ペンの上に書く。
struct NoteCaption: View {
    var text: String

    var body: some View {
        Text(text).font(Look.shared.font(17, relativeTo: .subheadline)).foregroundStyle(Paper.ink)
            .padding(.horizontal, 5)
            .background(alignment: .bottom) { Marker(color: Paper.named(NoteTitle.color(text)), delay: 0.05).frame(height: 9).padding(.horizontal, -3) }
            .padding(.bottom, 4)
    }
}

/// 罫線の上の 1 行。選んだ行には、付せんをはる。
struct NoteRow: View {
    var isSelected: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            if isSelected {
                RibbonFlag().fill(Paper.named("hlY"))
                    .overlay(alignment: .leading) { Paper.named("yellow").frame(width: 6) }
                    .shadow(color: .black.opacity(0.14), radius: 1.5, y: 1.5)
                    .padding(.vertical, 5)
            }
            // まとまりの最後の行は、角の丸みで線の端が切れるので、どの行も少し内側に引く
            Paper.rule.frame(height: 1.2).padding(.horizontal, 16)
        }
    }
}

/// 紙を丸く切ったシール
struct NoteSticker: View {
    var color: Color
    var isPressed = false

    var body: some View {
        let light = LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0), .black.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
        Circle().fill(Paper.named("white"))
            .shadow(color: .black.opacity(isPressed ? 0.12 : 0.24), radius: isPressed ? 1 : 3, y: isPressed ? 0.5 : 2)
            .overlay { Circle().fill(color).overlay { Circle().fill(light) }.padding(2.5) }
            .overlay { Circle().strokeBorder(Paper.onAccent.opacity(0.4), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [4, 3.6])).padding(6) }
    }
}

/// スイッチ。入れると、緑のマーカーで塗って、印を付ける。
struct NoteSwitch: View {
    var isOn: Bool

    var body: some View {
        let back: Color = isOn ? Paper.named("hlG") : Paper.card
        PenBox(fill: back, radius: 15, seed: 21)
            .overlay(alignment: isOn ? .trailing : .leading) {
                ZStack {
                    PenSlip(radius: 12, seed: 5).fill(Paper.card).shadow(color: .black.opacity(0.22), radius: 1.5, y: 1.5)
                    PenSlip(radius: 12, seed: 5, isOpen: true).stroke(Paper.ink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    CheckMark().trim(from: 0, to: isOn ? 1 : 0).stroke(Paper.record, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)).padding(6)
                }
                .frame(width: 25, height: 25)
                .padding(.horizontal, 3.5)
            }
    }
}

/// 再生の線。聞いた所まで、字が書いてある。
struct NoteSlider: View {
    var ratio: Double
    var width: CGFloat
    var isHeld: Bool

    var body: some View {
        let here = width * ratio, pen: CGFloat = isHeld ? 62 : 52
        ZStack(alignment: .leading) {
            Capsule().fill(Paper.rule).frame(height: 2).offset(y: 7)
            Scribble().stroke(Paper.faint.opacity(0.3), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            Scribble().stroke(Paper.pen, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .mask(alignment: .leading) { Rectangle().frame(width: here).padding(.vertical, -10) }
            // 絵の中のペン先は、左上の角の近くにある
            ArtImage("penTip").frame(width: pen).offset(x: here - pen * 0.021, y: 6 + pen * 0.374)
        }
    }
}

/// 続けて書いた字のように見える線
struct Scribble: Shape {
    func path(in rect: CGRect) -> Path {
        var dice = Dice(11), path = Path(), x = Double(rect.minX)
        let base = Double(rect.midY) + 5, end = Double(rect.maxX)
        while x < end - 4 {
            path.move(to: CGPoint(x: x, y: base))
            for _ in 0..<(3 + Int(dice.roll() * 5)) where x < end - 4 {
                let w = 4.5 + dice.roll() * 3.5, h = 5 + dice.roll() * 9
                path.addCurve(to: CGPoint(x: x + w * 0.9, y: base - h), control1: CGPoint(x: x + w * 0.9, y: base - 1), control2: CGPoint(x: x + w * 1.5, y: base - h * 0.7))
                path.addCurve(to: CGPoint(x: x + w, y: base), control1: CGPoint(x: x + w * 0.2, y: base - h * 1.1), control2: CGPoint(x: x + w * 0.3, y: base + 0.5))
                x += w
            }
            x += 6 + dice.roll() * 5
        }
        return path
    }
}

/// 進み具合。枠の中を、左から色鉛筆で塗っていく。
struct NotePencilBar: View {
    var ratio: Double

    var body: some View {
        GeometryReader { place in
            let here = place.size.width * min(max(ratio, 0.01), 1)
            ZStack(alignment: .leading) {
                PenSlip(radius: 6, seed: 12).fill(Paper.card)
                Hatch().stroke(Paper.accent, style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
                    .mask(alignment: .leading) { Rectangle().frame(width: here).padding(.vertical, -4) }
                PenSlip(radius: 6, seed: 12, isOpen: true).stroke(Paper.ink, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 15)
            // 鉛筆の先は、絵の左下の角にある
            .overlay(alignment: .bottomLeading) { ArtImage("pencil").frame(width: 46, height: 37).offset(x: here - 2, y: -5) }
        }
        .frame(height: 15)
        .padding(.top, 20)
    }
}

/// 色鉛筆を、ななめに行ったり来たりさせた線
private struct Hatch: Shape {
    func path(in rect: CGRect) -> Path {
        var dice = Dice(41), path = Path(), x = rect.minX + 2, isUp = true
        path.move(to: CGPoint(x: x, y: rect.maxY - 2))
        while x < rect.maxX - 6 {
            x += isUp ? 4.4 : -0.6
            let y: CGFloat = isUp ? rect.minY + 2.4 : rect.maxY - 2.4
            path.addLine(to: CGPoint(x: x + CGFloat(dice.shake(0.7)), y: y + CGFloat(dice.shake(0.7))))
            isUp.toggle()
        }
        return path
    }
}
