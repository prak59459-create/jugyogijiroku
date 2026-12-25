import MinutesArt
import SwiftUI

/// 拭いた跡の残る黒板
struct BoardBackdrop: View {
    var body: some View {
        let shade = Gradient(stops: [.init(color: .clear, location: 0.55), .init(color: Color.black.opacity(0.22), location: 1)])
        ZStack {
            Paper.page
            Grain(name: "smear", tint: "dust", scale: 2.8).opacity(0.9)
            EllipticalGradient(gradient: shade, center: UnitPoint(x: 0.5, y: 0.42), startRadiusFraction: 0, endRadiusFraction: 0.78)
        }
    }
}

/// 黒板の下の、チョークと黒板消しを置く所。白いチョークは、授業が進むと短くなる。
struct BoardTray: View {
    /// 白いチョークの残り（0 から 1）
    var left: Double = 1

    static let height: CGFloat = 40

    var body: some View {
        let wood = LinearGradient(colors: [Paper.named("woodLight"), Paper.named("wood"), Paper.named("woodDark")], startPoint: .top, endPoint: .bottom)
        let edge = LinearGradient(colors: [Paper.named("wood"), Paper.named("woodDark")], startPoint: .top, endPoint: .bottom)
        Rectangle().fill(wood)
            .overlay { Grain(name: "smear", tint: "dust", scale: 1.6).opacity(0.5) }
            .overlay(alignment: .top) { Color.white.opacity(0.25).frame(height: 1.5) }
            .overlay(alignment: .bottom) { edge.frame(height: 12).overlay(alignment: .top) { Color.white.opacity(0.2).frame(height: 1) } }
            .frame(height: BoardTray.height)
            .shadow(color: .black.opacity(0.35), radius: 7, y: -5)
            .overlay(alignment: .bottomLeading) { chalks.padding(.leading, 52).padding(.bottom, 9) }
            .overlay(alignment: .bottomTrailing) { ArtImage("eraser").frame(width: 118, height: 52).padding(.trailing, 70).padding(.bottom, 14) }
            .background(Paper.named("woodDark"), ignoresSafeAreaEdges: .bottom)
            .accessibilityHidden(true)
    }

    private var chalks: some View {
        HStack(alignment: .bottom, spacing: 9) {
            stick("white", 26 + 60 * left)
            stick("red", 38).rotationEffect(.degrees(-4))
            stick("yellow", 52)
            stick("blue", 24).rotationEffect(.degrees(6))
        }
    }

    private func stick(_ color: String, _ width: CGFloat) -> some View {
        let light = LinearGradient(stops: [.init(color: .white.opacity(0.55), location: 0), .init(color: .white.opacity(0), location: 0.5), .init(color: .black.opacity(0), location: 0.5), .init(color: .black.opacity(0.14), location: 1)], startPoint: .top, endPoint: .bottom)
        return UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 5, bottomTrailingRadius: 2, topTrailingRadius: 4)
            .fill(Paper.named(color)).overlay { light.clipShape(.rect(cornerRadius: 4)) }
            .frame(width: width, height: 11)
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1.5)
    }
}

/// 磁石で止めた、紙の知らせ
struct BoardPaper: ViewModifier {
    var seed: Int

    func body(content: Content) -> some View {
        var dice = Dice(seed)
        let turn = dice.shake(0.7), colors = [Color(red: 0.90, green: 0.34, blue: 0.31), Color(red: 0.24, green: 0.52, blue: 0.86), Color(red: 0.95, green: 0.72, blue: 0.22)]
        let magnet = colors[Int(dice.roll() * 2.99)], ink = Color(red: 0.16, green: 0.18, blue: 0.19)
        return content
            .foregroundStyle(ink, Color(red: 0.36, green: 0.37, blue: 0.40))
            .environment(\.colorScheme, .light)
            .environment(\.lookSurface, .paper)
            .tint(Paper.named("paperAccent"))
            .padding(.top, 8)
            .background { sheet }
            .overlay(alignment: .top) { Magnet(color: magnet).offset(y: -11) }
            .rotationEffect(.degrees(turn))
            .padding(.top, 10)
    }

    private var sheet: some View {
        Rectangle().fill(Color(red: 0.984, green: 0.973, blue: 0.925))
            .overlay { LinearGradient(colors: [.black.opacity(0), .black.opacity(0.05)], startPoint: UnitPoint(x: 0.3, y: 0), endPoint: .bottomTrailing) }
            .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
            .shadow(color: .black.opacity(0.28), radius: 7, y: 6)
    }
}

private struct Magnet: View {
    var color: Color

    var body: some View {
        let shine = RadialGradient(colors: [.white.opacity(0.75), .white.opacity(0)], center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: 9)
        let shade = RadialGradient(colors: [.clear, .black.opacity(0.32)], center: UnitPoint(x: 0.45, y: 0.4), startRadius: 8, endRadius: 15)
        Circle().fill(color).overlay { Circle().fill(shade) }.overlay { Circle().fill(shine) }
            .frame(width: 26, height: 26)
            .shadow(color: .black.opacity(0.4), radius: 2.5, y: 3)
            .accessibilityHidden(true)
    }
}

/// チョークのボタン。main は塗りつぶし、ほかは丸で囲む。
struct BoardButton: View {
    var configuration: ButtonStyleConfiguration
    var isMain: Bool
    var color: Color?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.lookSurface) private var surface

    var body: some View {
        let isLarge = controlSize == .large || controlSize == .extraLarge
        configuration.label
            .font(Look.shared.font(isLarge ? 20 : 17))
            .foregroundStyle(ink)
            .environment(\.lookIconColor, isMain ? ink : nil)
            .padding(.horizontal, isLarge ? 22 : 16)
            .frame(minHeight: isLarge ? 50 : 38)
            .background { back }
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.18), value: configuration.isPressed)
    }

    private var ink: Color {
        if surface == .paper { return isMain ? .white : color ?? Paper.named("paperAccent") }
        return isMain ? Paper.on(color) : color ?? Paper.ink
    }

    @ViewBuilder private var back: some View {
        if surface == .paper {
            let line = color ?? Paper.named("paperAccent")
            if isMain { Capsule().fill(line) } else { Capsule().strokeBorder(line.opacity(0.55), lineWidth: 1.4) }
        } else if isMain {
            RoundedRectangle(cornerRadius: 10).fill(color ?? Paper.accent)
                .mask { Grain(name: "chalk").overlay(Color.black.opacity(0.82)) }
        } else {
            Chalk { [ChalkStroke(path: Rough.loop($0, 9), color: color ?? Paper.faint, width: 2)] }
        }
    }
}

/// 見出し。下に、色のチョークで線を引く。
struct BoardTitle: View {
    var text: String
    var size: CGFloat
    var style: Font.TextStyle

    var body: some View {
        Text(text).font(Look.shared.font(size, relativeTo: style)).foregroundStyle(Paper.ink).chalked()
            .padding(.bottom, 7)
            .background(alignment: .bottom) {
                ChalkWriting(seconds: 0.35) { rect in
                    let line = Rough.line(CGPoint(x: rect.minX - 4, y: rect.midY), CGPoint(x: rect.maxX + 14, y: rect.midY - 1), text.count + 3)
                    return [ChalkStroke(path: line, color: Paper.accent, width: 3)]
                }
                .frame(height: 6)
            }
    }
}

/// 議事録の見出し。白で書いて、色のチョークの四角で囲む。
struct BoardHeading: View {
    var text: String

    var body: some View {
        let color: Color = Paper.named(HeadingColor.name(text)), seed = text.count + 70
        Text(text).font(Look.shared.font(23, relativeTo: .title3)).foregroundStyle(Paper.ink).chalked()
            .padding(.horizontal, 14).padding(.vertical, 5)
            .background {
                ChalkWriting(seconds: 0.55) { rect in
                    // チョークを寝かせて、中をうすく塗る
                    let shade = Rough.line(CGPoint(x: rect.minX + rect.height * 0.4, y: rect.midY + 1), CGPoint(x: rect.maxX - rect.height * 0.4, y: rect.midY - 1), seed)
                    var strokes: [ChalkStroke] = Rough.box(rect, seed).map { ChalkStroke(path: $0, color: color, width: 2.7) }
                    strokes.append(ChalkStroke(path: shade, color: color.opacity(0.2), width: rect.height * 0.72))
                    return strokes
                }
            }
            .padding(.leading, 2)
    }
}

/// 宿題の印。四角の中に印を書き、終わったものは花丸にする。
struct BoardCheck: View {
    var isOn: Bool
    var scale: CGFloat

    var body: some View {
        ZStack {
            Chalk { rect in Rough.box(rect, 51, over: 1.6).map { ChalkStroke(path: $0, color: Paper.ink, width: 2.2 * scale) } }.padding(3 * scale).opacity(isOn ? 0.55 : 1)
            // 赤いチョークの印は、四角からはみ出す
            if isOn { ArtView("check").frame(width: 46 * scale, height: 46 * scale).offset(x: 3 * scale, y: -4 * scale) }
        }
        .frame(width: 28 * scale, height: 28 * scale)
    }
}
