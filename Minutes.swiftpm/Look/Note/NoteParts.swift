import MinutesArt
import SwiftUI

/// ノートの紙。目を近づけると、繊維が見える。
struct NoteBackdrop: View {
    var body: some View {
        ZStack {
            Paper.page
            Grain(name: "paper", tint: "fibre", scale: 1)
        }
    }
}

/// 上の段。机の上に、ノートの見出しの札が出ている。
struct NoteDesk: View {
    /// ノートの紙が見えている高さ
    static let lip: CGFloat = 14

    var body: some View {
        let light = LinearGradient(colors: [Paper.named("deskDark"), Paper.named("desk")], startPoint: .top, endPoint: .bottom)
        Rectangle().fill(light)
            .overlay {
                Canvas { context, size in
                    // 木目
                    var y: CGFloat = 5
                    var index = 0
                    while y < size.height {
                        var line = Path()
                        let wave = CGFloat(index % 4) * 3
                        line.move(to: CGPoint(x: -10, y: y))
                        line.addCurve(to: CGPoint(x: size.width + 10, y: y - 1), control1: CGPoint(x: size.width * 0.3, y: y - 4 - wave), control2: CGPoint(x: size.width * 0.62, y: y + 6 + wave))
                        context.stroke(line, with: .color(Color.black.opacity(0.06)), lineWidth: 1 + CGFloat(index % 3))
                        y += 11
                        index += 1
                    }
                }
            }
            .overlay(alignment: .bottom) {
                UnevenRoundedRectangle(topLeadingRadius: NoteDesk.lip, topTrailingRadius: NoteDesk.lip).fill(Paper.page)
                    .overlay(alignment: .top) { UnevenRoundedRectangle(topLeadingRadius: NoteDesk.lip, topTrailingRadius: NoteDesk.lip).stroke(Color.white.opacity(Look.shared.isNight ? 0.16 : 0.7), lineWidth: 1).frame(height: 40) }
                    .frame(height: NoteDesk.lip).clipped()
                    .shadow(color: .black.opacity(0.22), radius: 4, y: -2)
            }
            .clipped()
    }
}

/// ノートの上に出ている、見出しの札
struct NoteTab: View {
    var title: String
    var icon: String
    var isSelected: Bool
    var showsIcon: Bool

    var body: some View {
        let back: Color = isSelected ? Paper.page : Paper.named(NoteTab.color(icon))
        let low = LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.55), .init(color: .black.opacity(isSelected ? 0 : 0.2), location: 1)], startPoint: .top, endPoint: .bottom)
        HStack(spacing: 7) {
            if showsIcon { ArtImage("icon." + icon).frame(width: isSelected ? 31 : 27, height: isSelected ? 31 : 27) }
            Text(title).font(Look.shared.font(isSelected ? 20 : 17.5)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(isSelected ? Paper.accent : Paper.ink)
        .padding(.horizontal, 24)
        .frame(minWidth: 128, minHeight: isSelected ? 47 : 40)
        .background {
            TabShape().fill(back)
                .overlay { TabShape().fill(low) }
                .overlay(alignment: .top) { Color.white.opacity(Look.shared.isNight ? 0.2 : 0.7).frame(height: 1.5).padding(.horizontal, 25) }
                .padding(.bottom, isSelected ? -NoteDesk.lip : 0)
                .shadow(color: .black.opacity(isSelected ? 0 : 0.16), radius: 2, y: -1)
        }
        .frame(minHeight: 47, alignment: .bottom)
        .contentShape(.rect)
        .animation(.spring(duration: 0.3), value: isSelected)
    }

    private static func color(_ icon: String) -> String {
        switch icon {
        case "today": "hlY"
        case "minutes": "hlB"
        case "study": "hlP"
        case "homework": "hlG"
        default: "hlV"
        }
    }
}

/// 札の形。下に向かって、少し広がる。
private struct TabShape: Shape {
    func path(in rect: CGRect) -> Path {
        let left = rect.minX, right = rect.maxX, top = rect.minY, bottom = rect.maxY
        var path = Path()
        path.move(to: CGPoint(x: left, y: bottom))
        path.addCurve(to: CGPoint(x: left + 8, y: bottom - 9), control1: CGPoint(x: left + 6, y: bottom), control2: CGPoint(x: left + 7, y: bottom - 4))
        path.addLine(to: CGPoint(x: left + 11, y: top + 12))
        path.addQuadCurve(to: CGPoint(x: left + 24, y: top), control: CGPoint(x: left + 12.5, y: top))
        path.addLine(to: CGPoint(x: right - 24, y: top))
        path.addQuadCurve(to: CGPoint(x: right - 11, y: top + 12), control: CGPoint(x: right - 12.5, y: top))
        path.addLine(to: CGPoint(x: right - 8, y: bottom - 9))
        path.addCurve(to: CGPoint(x: right, y: bottom), control1: CGPoint(x: right - 7, y: bottom - 4), control2: CGPoint(x: right - 6, y: bottom))
        path.closeSubpath()
        return path
    }
}

/// ノートのボタン。main は、糸で縫った札。ほかは、ペンで囲む。
struct NoteButton: View {
    var configuration: ButtonStyleConfiguration
    var isMain: Bool
    var color: Color?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let isLarge = controlSize == .large || controlSize == .extraLarge
        configuration.label
            .font(Look.shared.font(isLarge ? 20 : 17))
            .foregroundStyle(isMain ? Paper.on(color) : color ?? Paper.ink)
            .environment(\.lookIconColor, isMain ? Paper.on(color) : nil)
            .padding(.horizontal, isLarge ? 22 : 16)
            .frame(minHeight: isLarge ? 52 : 40)
            .background { back }
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.18), value: configuration.isPressed)
    }

    @ViewBuilder private var back: some View {
        if isMain {
            StitchedLabel(color: color ?? Paper.accent, isPressed: configuration.isPressed)
        } else {
            PenBox(color: color ?? Paper.ink, seed: 5)
        }
    }
}

/// 縁を糸で縫った札
struct StitchedLabel: View {
    var color: Color
    var isPressed = false

    var body: some View {
        let light = LinearGradient(stops: [.init(color: .white.opacity(0.14), location: 0), .init(color: .white.opacity(0), location: 0.4), .init(color: .black.opacity(0.14), location: 1)], startPoint: .top, endPoint: .bottom)
        RoundedRectangle(cornerRadius: 9).fill(color)
            .overlay { RoundedRectangle(cornerRadius: 9).fill(light) }
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Paper.on(color).opacity(0.45), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [5, 4])).padding(4) }
            .shadow(color: .black.opacity(isPressed ? 0.1 : 0.22), radius: isPressed ? 1 : 4, y: isPressed ? 1 : 3)
    }
}

/// 見出し。蛍光ペンを引いた上に書く。
struct NoteTitle: View {
    var text: String
    var level: LookTitle.Level
    var size: CGFloat
    var style: Font.TextStyle

    var body: some View {
        Text(text).font(Look.shared.font(size, relativeTo: style)).foregroundStyle(Paper.ink)
            .padding(.horizontal, level == .item ? 0 : 6)
            .background(alignment: .bottom) {
                if level != .item { Marker(color: Paper.named(level == .page ? "hlY" : NoteTitle.color(text)), delay: 0.1).frame(height: size * 0.5).padding(.horizontal, -5) }
            }
    }

    static func color(_ text: String) -> String {
        let names = ["hlB", "hlP", "hlG", "hlO", "hlV"]
        return names[text.unicodeScalars.reduce(0) { $0 + Int($1.value) } % names.count]
    }
}

/// 議事録の見出し。ページの端にはる、見出しの付せん。
struct NoteHeading: View {
    var text: String

    var body: some View {
        let name = HeadingColor.name(text)
        Text(text).font(Look.shared.font(22, relativeTo: .title3)).foregroundStyle(Paper.ink)
            .padding(.leading, 18).padding(.trailing, 24).padding(.vertical, 4)
            .background {
                RibbonFlag().fill(Paper.named(NoteHeading.marker(name)))
                    .overlay(alignment: .leading) { Paper.named(name).frame(width: 7) }
                    .shadow(color: .black.opacity(0.14), radius: 1.5, y: 1.5)
            }
    }

    static func marker(_ name: String) -> String {
        switch name {
        case "red", "pink": "hlP"
        case "blue": "hlB"
        case "green": "hlG"
        case "purple": "hlV"
        case "yellow": "hlY"
        default: "hlO"
        }
    }
}

/// 終わったかの印。ペンで描いた四角に、赤で印を付ける。
struct NoteCheck: View {
    var isOn: Bool
    var scale: CGFloat

    var body: some View {
        ZStack {
            PenBox(width: 1.9 * scale, radius: 5 * scale, seed: 3).padding(3 * scale)
            CheckMark().trim(from: 0, to: isOn ? 1 : 0)
                .stroke(Paper.record, style: StrokeStyle(lineWidth: 3.6 * scale, lineCap: .round, lineJoin: .round))
                .animation(Look.shared.moves ? .easeOut(duration: 0.25) : nil, value: isOn)
        }
        .frame(width: 28 * scale, height: 28 * scale)
    }
}

struct CheckMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.18, y: rect.minY + rect.height * 0.46))
        path.addQuadCurve(to: CGPoint(x: rect.minX + rect.width * 0.44, y: rect.minY + rect.height * 0.78), control: CGPoint(x: rect.minX + rect.width * 0.34, y: rect.minY + rect.height * 0.58))
        path.addQuadCurve(to: CGPoint(x: rect.minX + rect.width * 1.08, y: rect.minY - rect.height * 0.06), control: CGPoint(x: rect.minX + rect.width * 0.62, y: rect.minY + rect.height * 0.3))
        return path
    }
}

/// 白い紙。角に、マスキングテープ。
struct NoteCard: ViewModifier {
    var seed: Int

    func body(content: Content) -> some View {
        let colors = ["hlG", "hlB", "hlP", "hlO"], pattern = WashiTape.Pattern(rawValue: seed % 3) ?? .slant
        return content
            .background {
                RoundedRectangle(cornerRadius: 5).fill(Paper.card)
                    .shadow(color: .black.opacity(0.1), radius: 1, y: 1)
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 4)
            }
            .overlay(alignment: .topTrailing) {
                WashiTape(color: Paper.named(colors[seed % colors.count]), pattern: pattern).frame(width: 88, height: 22)
                    .rotationEffect(.degrees(3)).offset(x: -26, y: -12)
            }
    }
}

/// 付せんに書いた知らせ
struct NoteNotice: ViewModifier {
    var seed: Int

    func body(content: Content) -> some View {
        var dice = Dice(seed)
        let turn = dice.shake(0.7), colors = ["hlP", "hlB", "hlG", "hlO", "hlV"]
        return content
            .padding(.bottom, 6)
            .environment(\.lookSurface, .sticky)
            .background { Sticky(color: Paper.named(colors[abs(seed) % colors.count]), curl: 20) }
            .rotationEffect(.degrees(turn))
    }
}

/// 画面の上か下の帯。ページの側の端に、二重の罫線。
struct NoteBar: View {
    var edge: VerticalEdge

    var body: some View {
        Paper.card
            .overlay(alignment: edge == .bottom ? .top : .bottom) {
                VStack(spacing: 3) {
                    Paper.rule.frame(height: edge == .bottom ? 1.5 : 1)
                    Paper.rule.frame(height: edge == .bottom ? 1 : 1.5)
                }
            }
            .shadow(color: .black.opacity(0.12), radius: 5, y: edge == .bottom ? -2 : 2)
    }
}

/// ノートの、赤い二重の縦線
struct NoteMarginLine: View {
    var body: some View {
        HStack(spacing: 2.5) {
            Paper.margin.frame(width: 1.8)
            Paper.margin.opacity(0.5).frame(width: 1)
        }
    }
}

/// ノートの左の、とじ穴と、赤い縦線
struct NoteBinding: View {
    /// 縦線の場所
    static let margin: CGFloat = 86

    var body: some View {
        let desk = Paper.named("desk"), hole = desk.shadow(.inner(color: .black.opacity(0.4), radius: 3, y: 2))
        GeometryReader { place in
            let count = max(Int((place.size.height - 34) / 74), 1)
            ForEach(0..<count, id: \.self) { index in
                Circle().fill(hole)
                    .overlay { Circle().stroke(Color.white.opacity(Look.shared.isNight ? 0.1 : 0.6), lineWidth: 1).offset(y: 1) }
                    .frame(width: 22, height: 22)
                    .position(x: 28, y: 50 + CGFloat(index) * 74)
            }
            NoteMarginLine().frame(height: place.size.height).offset(x: NoteBinding.margin)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
