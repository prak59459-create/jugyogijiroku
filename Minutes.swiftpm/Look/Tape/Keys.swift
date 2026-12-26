import MinutesArt
import SwiftUI

/// 押しこめるボタンの形。厚みがあり、isDown の間は沈む。
struct KeyCap: View {
    /// 面の色。決めなければ、デッキのプラスチック。
    var color: Color?
    var radius: CGFloat = 7
    /// 押していない時の厚み
    var depth: CGFloat = 5
    var isDown = false

    var body: some View {
        let sink = KeyCap.sink(depth, isDown)
        ZStack {
            side.padding(.top, depth)
                .shadow(color: .black.opacity(isDown ? 0.12 : 0.26), radius: isDown ? 1 : depth * 0.7, y: isDown ? 1 : depth * 0.6)
            top.padding(.top, sink).padding(.bottom, depth - sink)
        }
    }

    /// 押した時に沈む深さ
    static func sink(_ depth: CGFloat, _ isDown: Bool) -> CGFloat { isDown ? depth * 0.76 : 0 }

    @ViewBuilder private var side: some View {
        let shape = RoundedRectangle(cornerRadius: radius + 1)
        if let color {
            shape.fill(color).overlay { shape.fill(Color.black.opacity(0.42)) }
        } else {
            shape.fill(Paper.named("plasticEdge")).overlay { shape.fill(Paper.named("plasticDark")).padding(.bottom, 1) }
        }
    }

    private var top: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        let hollow = LinearGradient(colors: [.black.opacity(0.26), .black.opacity(0.05)], startPoint: .top, endPoint: .bottom)
        let rim = LinearGradient(colors: [.white.opacity(isDown ? 0 : 0.55), .white.opacity(0), .black.opacity(0.12)], startPoint: .top, endPoint: .bottom)
        return face(shape)
            .overlay { shape.fill(hollow).opacity(isDown ? 1 : 0) }
            .overlay { shape.strokeBorder(rim, lineWidth: 1) }
    }

    @ViewBuilder private func face(_ shape: RoundedRectangle) -> some View {
        if let color {
            shape.fill(color).overlay { shape.fill(KeyCap.gloss) }
        } else {
            shape.fill(LinearGradient(colors: [Paper.named("plasticLight"), Paper.named("plastic")], startPoint: .top, endPoint: .bottom))
        }
    }

    /// 色の付いた面の、上の光と下のかげ
    static var gloss: LinearGradient {
        LinearGradient(stops: [.init(color: .white.opacity(0.3), location: 0), .init(color: .white.opacity(0), location: 0.42), .init(color: .black.opacity(0), location: 0.72), .init(color: .black.opacity(0.13), location: 1)], startPoint: .top, endPoint: .bottom)
    }
}

/// ボタンの面に載せるもの。沈む時は、面といっしょに下がる。
struct OnKey: ViewModifier {
    var depth: CGFloat
    var isDown: Bool

    func body(content: Content) -> some View { content.offset(y: KeyCap.sink(depth, isDown)).padding(.bottom, depth) }
}

/// ボタンを並べる、くぼんだ黒いみぞ
struct KeySlot: View {
    var radius: CGFloat = 9

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius), shine: Double = Look.shared.isNight ? 0.14 : 0.7
        shape.fill(Paper.named("deckDark").shadow(.inner(color: .black.opacity(0.7), radius: 3, y: 2)))
            .overlay { shape.strokeBorder(LinearGradient(colors: [.black.opacity(0.35), .white.opacity(shine)], startPoint: .center, endPoint: .bottom), lineWidth: 1) }
    }
}

/// デッキのボタン。押すと、厚みの分だけ沈む。
struct TapeButton: View {
    var configuration: ButtonStyleConfiguration
    var isMain: Bool
    var color: Color?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let isLarge = controlSize == .large || controlSize == .extraLarge, isPressed = configuration.isPressed, depth: CGFloat = isLarge ? 6 : 4.5
        let ink: Color = isMain ? Paper.on(color) : color ?? Paper.ink
        let cap: Color? = isMain ? color ?? Paper.accent : nil
        // 色を決めていないボタンの絵は、しま模様のまま見せる
        let picture: Color? = isMain || color != nil ? ink : nil
        configuration.label
            .font(Look.shared.pop(isLarge ? 19 : 16))
            .foregroundStyle(ink)
            .environment(\.lookIconColor, picture)
            .padding(.horizontal, isLarge ? 20 : 15)
            .frame(minHeight: isLarge ? 48 : 38)
            .modifier(OnKey(depth: depth, isDown: isPressed))
            .background { KeyCap(color: cap, radius: isLarge ? 9 : 7, depth: depth, isDown: isPressed) }
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(isPressed ? .easeOut(duration: 0.05) : .spring(duration: 0.26, bounce: 0.5), value: isPressed)
    }
}

/// 絵だけの丸いボタン
struct TapeRound: View {
    var isPressed: Bool

    var body: some View {
        ZStack {
            Circle().fill(Paper.accent).overlay { Circle().fill(Color.black.opacity(0.42)) }.padding(.top, 4)
                .shadow(color: .black.opacity(0.26), radius: 3, y: 2)
            Circle().fill(Paper.accent).overlay { Circle().fill(KeyCap.gloss) }.overlay { Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 1) }
                .padding(.bottom, 4).offset(y: isPressed ? 3 : 0)
        }
    }
}

/// 2 つか 3 つから 1 つを選ぶボタン。選んだものは、沈んだままになる。
struct TapeSegment: View {
    var title: String
    var isOn: Bool

    var body: some View {
        Text(title).font(Look.shared.pop(16)).foregroundStyle(isOn ? Paper.accent : Paper.ink)
            .padding(.horizontal, 15).frame(minHeight: 34)
            .modifier(OnKey(depth: 4, isDown: isOn))
            .background { KeyCap(radius: 5, depth: 4, isDown: isOn) }
            .contentShape(.rect)
            .animation(Look.shared.moves ? .spring(duration: 0.26, bounce: 0.45) : nil, value: isOn)
    }
}

// MARK: ページを選ぶボタン

/// ページを選ぶボタン。昔のデッキのように、選ぶと沈んだままになり、ランプがともる。
struct TapeTab: View {
    var title: String
    var icon: String
    var isSelected: Bool
    var showsIcon: Bool

    var body: some View {
        HStack(spacing: 8) {
            if showsIcon { ArtImage("icon." + icon).frame(width: 27, height: 27) }
            Text(title).font(Look.shared.pop(17.5)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(isSelected ? Paper.accent : Paper.ink)
        .padding(.horizontal, 16)
        .frame(minWidth: 146, minHeight: 44)
        .overlay(alignment: .top) { lamp.padding(.top, 5) }
        .modifier(OnKey(depth: 6, isDown: isSelected))
        .background { KeyCap(depth: 6, isDown: isSelected) }
        .contentShape(.rect)
        .animation(Look.shared.moves ? .spring(duration: 0.3, bounce: 0.5) : nil, value: isSelected)
    }

    private var lamp: some View {
        let light: Color = Paper.named("stripeB"), off: Color = Paper.named("plasticEdge")
        return Capsule().fill(isSelected ? light : off.opacity(0.4)).frame(width: 18, height: 3.5)
            .shadow(color: light.opacity(isSelected ? 0.95 : 0), radius: 4)
    }
}

/// ページを選ぶボタンを置く台
struct TapeShelf<Content: View>: View {
    var content: Content

    var body: some View {
        content
            .padding(.horizontal, 5).padding(.top, 5).padding(.bottom, 4)
            .background { KeySlot(radius: 11) }
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background { TapeBar(edge: .top).ignoresSafeArea(edges: .top) }
            .zIndex(1)
    }
}
