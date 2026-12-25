import MinutesArt
import SwiftUI

// MARK: ボタン

/// 太い筆で引いた、墨の帯
struct InkSlab: View {
    var seed = 2
    var tail: Double = 0.5
    var color: Color?

    var body: some View {
        let shape = InkSwath(seed: seed, tail: tail)
        shape.fill(color ?? Paper.named("sumi"))
            .overlay { if let hairs = Grain.paint("sumi", "page", scale: 0.42) { shape.fill(hairs).opacity(0.09) } }
    }
}

/// 左から右へ、一気に引いて見せる
struct InkSweep: View {
    var seed = 2
    var tail: Double = 0.36
    @State private var reach = 0.0

    var body: some View {
        let shown: Double = Look.shared.moves ? reach : 1
        InkSlab(seed: seed, tail: tail)
            .mask(alignment: .leading) { Rectangle().scaleEffect(x: shown, anchor: .leading) }
            .onAppear { withAnimation(.timingCurve(0.3, 0.1, 0.3, 1, duration: 0.42)) { reach = 1 } }
    }
}

/// 判を押した地。色のむらと、紙の目を残す。
struct InkSealBack: View {
    var color: Color
    var seed = 7

    var body: some View {
        let shape = SealShape(seed: seed)
        shape.fill(color).overlay { if let grain = Grain.paint("sumi", "page", scale: 0.6) { shape.fill(grain).opacity(0.1) } }
    }
}

/// ふつうのボタンは筆の枠、いちばん押してほしいボタンは墨の帯、録音は朱の判
struct InkButton: View {
    var configuration: ButtonStyleConfiguration
    var isMain: Bool
    var color: Color?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let isLarge = controlSize == .large || controlSize == .extraLarge, isSmall = controlSize == .mini, isPressed = configuration.isPressed
        let side: CGFloat = isLarge ? 21 : isSmall ? 9 : 16, size: CGFloat = isLarge ? 21 : isSmall ? 15.5 : 17.5
        configuration.label
            .font(Look.shared.font(size))
            .foregroundStyle(ink)
            // 枠だけのボタンの絵は、墨と朱の 2 色のままにする
            .environment(\.lookIconColor, isMain || color != nil ? ink : nil)
            .padding(.leading, side).padding(.trailing, side + (isBlack ? 14 : 0))
            .frame(minHeight: isLarge ? 54 : 42)
            .background { back(isPressed) }
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.42)
            .scaleEffect(isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: isPressed)
    }

    private var isBlack: Bool { isMain && color == nil }

    private var ink: Color {
        if isBlack { return Paper.named("onSumi") }
        return isMain ? Paper.on(color) : color ?? Paper.ink
    }

    @ViewBuilder private func back(_ isPressed: Bool) -> some View {
        if isBlack {
            InkSlab(tail: 0.4).opacity(isPressed ? 0.8 : 1)
        } else if isMain {
            InkSealBack(color: color ?? Paper.accent).opacity(isPressed ? 0.8 : 1)
        } else {
            InkFrame(line: isPressed ? 4 : 2.4).fill(color ?? Paper.named("sumi")).background { Paper.card.opacity(0.65).padding(5) }
        }
    }
}

/// 絵だけの丸いボタン。朱の丸い判。
struct InkRound: View {
    var body: some View {
        InkBlot(seed: 5, rag: 0.035).fill(Paper.accent)
            .overlay { InkBlot(seed: 9, rag: 0.03).stroke(Paper.onAccent.opacity(0.7), lineWidth: 1.3).padding(4) }
    }
}

// MARK: 選ぶもの

/// スイッチ。切ると、うすい月と鳥。入れると、海から日がのぼる。
struct InkSwitch: View {
    var isOn: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            ArtImage("switch.off")
            ArtImage("switch.on").opacity(isOn ? 1 : 0)
            ZStack {
                ArtImage("knob.moon").opacity(isOn ? 0 : 1)
                ArtImage("knob.sun").opacity(isOn ? 1 : 0)
            }
            .frame(width: 26, height: 26)
            .offset(x: isOn ? 29 : 3)
        }
    }
}

/// 再生の線。筆の線の上を、帆かけ舟が進む。
struct InkSlider: View {
    var ratio: Double
    var width: CGFloat
    var isHeld: Bool

    var body: some View {
        let here = width * ratio, boat: CGFloat = isHeld ? 54 : 44
        ZStack(alignment: .leading) {
            InkRule(seed: 4).fill(Paper.named("usu").opacity(0.55)).frame(height: 5)
            InkRule(seed: 8).fill(Paper.named("sumi")).frame(height: 9).mask(alignment: .leading) { Rectangle().frame(width: max(here, 0.1)) }
            ArtView("boat.small").frame(width: boat, height: boat / 1.5).offset(x: here - boat / 2, y: -boat * 0.24)
        }
        .animation(.spring(duration: 0.22), value: isHeld)
    }
}

/// 2 つか 3 つから選ぶ所の、1 つ
struct InkSegment: View {
    var title: String
    var isOn: Bool

    var body: some View {
        Text(title).font(Look.shared.font(18.5)).foregroundStyle(isOn ? Paper.named("onSumi") : Paper.ink)
            .lineLimit(1).fixedSize()
            .padding(.leading, 15).padding(.trailing, 25)
            .frame(minHeight: 42)
            .background { if isOn { InkSweep(seed: 4, tail: 0.3) } }
            .contentShape(.rect)
    }
}

/// 字を打つ所。下に、筆の線を引く。
struct InkField: View {
    var body: some View {
        Deckle(seed: 12, rag: 0.8).fill(Paper.card.opacity(0.8))
            .overlay(alignment: .bottom) { InkRule(seed: 5).fill(Paper.named("sumi").opacity(0.8)).frame(height: 5).padding(.horizontal, 3) }
    }
}

/// 録音の画面に、大きく出す注意。筆の枠の紙。
struct InkAlert: View {
    var text: String
    var icon: String
    var color: String

    var body: some View {
        let tint: Color = Paper.named(color)
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { LookIcon(icon, color: tint) }
            .font(Look.shared.font(19, relativeTo: .headline))
            .foregroundStyle(Paper.ink)
            .padding(.horizontal, 22).padding(.vertical, 17)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { InkFrame(seed: 13, line: 3.6).fill(tint).background { InkPaper(seed: 13).overlay { tint.opacity(0.12).padding(4) }.padding(3) } }
    }
}

// MARK: 録音の印

/// 印のボタン。大きな石の判。押すと、判がしずんで、墨がにじむ。
struct InkMark: View {
    var name: String
    var label: String
    var count: Int
    var isPressed: Bool

    var body: some View {
        let ink: Color = Paper.over(name)
        VStack(spacing: 4) {
            ink.mask { ArtImage("mark." + name) }.aspectRatio(1, contentMode: .fit).frame(minHeight: 30, maxHeight: 118)
            Text(label).font(Look.shared.font(26, relativeTo: .title2)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.5)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { back(ink) }
        .overlay(alignment: .topTrailing) { InkCount(count: count, color: ink).padding(.trailing, 20).padding(.top, 18) }
        .scaleEffect(isPressed ? 0.965 : 1)
        .animation(.spring(duration: 0.2), value: isPressed)
    }

    private func back(_ ink: Color) -> some View {
        let seed = 3 + (["important", "exam", "homework", "unclear"].firstIndex(of: name) ?? 0)
        return InkSealBack(color: Paper.named(name), seed: seed)
            .overlay { SealShape(seed: seed + 6, inset: 9, chips: 4).stroke(ink, lineWidth: 2.4) }
            .overlay { InkSpecks(seed: seed).fill(Paper.page.opacity(0.7)) }
            .overlay { SealShape(seed: seed).fill(Color.black.opacity(isPressed ? 0.16 : 0)) }
            .background { stamp(seed) }
    }

    /// 印を付けた時に、上から判が落ちてきて、まわりに色がにじむ
    private func stamp(_ seed: Int) -> some View {
        SealShape(seed: seed).fill(Paper.named(name))
            .phaseAnimator([0.0, 1.0], trigger: Look.shared.moves ? count : 0) { view, spread in
                view.scaleEffect(1 + spread * 0.07).blur(radius: spread * 5).opacity(spread > 0 ? 0.75 : 0)
            } animation: { spread in spread > 0 ? .easeOut(duration: 0.12) : .easeIn(duration: 0.7) }
    }
}

/// 印の数。筆の数字で書く。
private struct InkCount: View {
    var count: Int
    var color: Color

    var body: some View {
        if count > 0 {
            HStack(spacing: -3) {
                ForEach(Array(String(count).enumerated()), id: \.offset) { item in
                    color.mask { ArtImage("digit." + String(item.element)) }.frame(width: 21, height: 36)
                }
            }
            .id(count)
            .transition(.scale(scale: 1.8).combined(with: .opacity))
            .animation(Look.shared.moves ? .spring(duration: 0.3, bounce: 0.3) : nil, value: count)
        }
    }
}

/// 判を押した時に、色が付かずに残った所
private struct InkSpecks: Shape {
    var seed: Int

    func path(in rect: CGRect) -> Path {
        var dice = Dice(seed * 7), path = Path()
        for index in 0..<16 {
            let size = 1 + dice.roll() * dice.roll() * 4.6, x = Double(rect.minX) + 12 + dice.roll() * Double(max(rect.width - 24, 1)), y = Double(rect.minY) + 12 + dice.roll() * Double(max(rect.height - 24, 1))
            path.addPath(Fude.blot(CGRect(x: x, y: y, width: size, height: size * 0.8), seed: index, rag: 0.3, count: 7))
        }
        return path
    }
}

// MARK: 上の札

/// ページを選ぶ札。選ぶと、太い筆を一気に引く。
struct InkTab: View {
    var title: String
    var icon: String
    var isSelected: Bool
    var showsIcon: Bool

    var body: some View {
        let ink: Color = isSelected ? Paper.named("onSumi") : Paper.ink
        HStack(spacing: 9) {
            if showsIcon {
                Group { if isSelected { ink.mask { ArtImage(stencil: "icon." + icon) } } else { ArtImage("icon." + icon) } }.frame(width: 29, height: 29)
            }
            Text(title).font(Look.shared.font(21)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(ink)
        .padding(.leading, 20).padding(.trailing, 34)
        .frame(minHeight: 50)
        .background { if isSelected { InkSweep() } }
        .contentShape(.rect)
    }
}

/// 札を並べる台。下に、端から端まで筆の線を引く。
struct InkShelf<Content: View>: View {
    var content: Content

    var body: some View {
        content.frame(maxWidth: .infinity).padding(.top, 2).padding(.bottom, 9)
            .overlay(alignment: .bottom) { InkRule(seed: 3).fill(Paper.named("sumi")).frame(height: 5).padding(.horizontal, 18).allowsHitTesting(false).accessibilityHidden(true) }
    }
}
