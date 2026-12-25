import SwiftUI

extension Look {
    /// 案内板の、点を並べて書く字
    func dots(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        _ = fontCount
        let name = "DotGothic16-Regular"
        return Look.has(name) ? Font.custom(name, size: size, relativeTo: style) : Font.system(size: size, weight: .medium, design: .monospaced)
    }
}

/// 絵を、すき間なく敷きつめる
struct ArtTiling: View {
    var name: String

    var body: some View {
        if let image = ArtShelf.image(name, Look.shared.palette, scale: 2) {
            Image(decorative: image, scale: 2).resizable(resizingMode: .tile)
        }
    }
}

/// 駅の壁。白いタイルが並ぶ。
struct StationBackdrop: View {
    var body: some View {
        let light: Double = Look.shared.isNight ? 0.04 : 0.4
        ArtTiling(name: "tile.wall")
            .overlay { LinearGradient(colors: [.white.opacity(light), .white.opacity(0)], startPoint: .top, endPoint: .center) }
    }
}

/// 濃い色の看板
struct StationPlate: View {
    var radius: CGFloat = 10

    var body: some View {
        let stops: [Gradient.Stop] = [.init(color: Paper.named("plateLight"), location: 0), .init(color: Paper.named("plate"), location: 0.25), .init(color: Paper.named("plateDark"), location: 1)]
        RoundedRectangle(cornerRadius: radius).fill(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Color.white.opacity(0.16), lineWidth: 1) }
            .shadow(color: .black.opacity(0.24), radius: 6, y: 4)
    }
}

/// 点が並んだ、光る案内板の地
struct StationLED: View {
    var radius: CGFloat = 5

    var body: some View {
        ArtTiling(name: "tile.led").clipShape(.rect(cornerRadius: radius))
    }
}

/// 駅の印。白い丸に、黒い縁。
struct StationDot: View {
    var color: Color = Paper.named("faceW")
    var size: CGFloat = 18

    var body: some View {
        Circle().fill(color)
            .overlay { Circle().strokeBorder(Paper.named("dark"), lineWidth: size * 0.19) }
            .frame(width: size, height: size)
    }
}

/// 鉄の縁に、塗った板をはめたボタンの形。main でない時は、白い板。
struct EnamelKey: View {
    var color: Color?
    var isPressed = false
    var radius: CGFloat = 7

    var body: some View {
        let isNight = Look.shared.isNight, top: Double = color == nil ? (isNight ? 0.09 : 0.9) : 0.24
        let shine: [Gradient.Stop] = [.init(color: .white.opacity(top), location: 0), .init(color: .white.opacity(0), location: 0.55), .init(color: .black.opacity(0), location: 0.55), .init(color: .black.opacity(0.07), location: 1)]
        RoundedRectangle(cornerRadius: radius).fill(color ?? Paper.named("steelDark"))
            .overlay {
                RoundedRectangle(cornerRadius: radius - 1.5).fill(color ?? Paper.card)
                    .overlay { RoundedRectangle(cornerRadius: radius - 1.5).fill(LinearGradient(stops: shine, startPoint: .top, endPoint: .bottom)) }
                    .padding(2)
            }
            .background { RoundedRectangle(cornerRadius: radius).fill(Color.black.opacity(isNight ? 0.8 : 0.2)).offset(y: isPressed ? 0 : 2.5) }
    }
}

/// 駅のボタン。押すと、板が沈む。
struct StationButton: View {
    var configuration: ButtonStyleConfiguration
    var isMain: Bool
    var color: Color?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let isLarge = controlSize == .large || controlSize == .extraLarge, isPressed = configuration.isPressed
        let ink: Color = isMain ? Paper.on(color) : color ?? Paper.ink
        configuration.label
            .font(Look.shared.font(isLarge ? 19 : 16.5))
            .foregroundStyle(ink)
            .environment(\.lookIconColor, ink)
            .padding(.horizontal, isLarge ? 20 : 14)
            .frame(minHeight: isLarge ? 50 : 40)
            .background { EnamelKey(color: isMain ? color ?? Paper.accent : nil, isPressed: isPressed) }
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.42)
            .offset(y: isPressed ? 2 : 0)
            .animation(.easeOut(duration: 0.08), value: isPressed)
    }
}

/// 駅名標の下の帯。まん中だけ黄色い。
struct StationBand: View {
    var height: CGFloat = 6

    var body: some View {
        HStack(spacing: 0) {
            Paper.named("sign").frame(width: height * 4)
            Paper.named("line")
        }
        .frame(height: height)
    }
}

/// 見出し。ページの題は、下に路線の色の帯を引く。
struct StationTitle: View {
    var text: String
    var level: LookTitle.Level
    var size: CGFloat
    var style: Font.TextStyle
    @Environment(\.lookSurface) private var surface

    var body: some View {
        let words = Text(text).font(Look.shared.font(size, relativeTo: style)).foregroundStyle(ink)
        if surface == .plate {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                words
                Text(Yomi.of(text).roman).font(.system(size: 16)).foregroundStyle(Paper.named("plateFaint"))
            }
            .lineLimit(1)
        } else if level == .page {
            words.padding(.bottom, 11).overlay(alignment: .bottom) { StationBand() }
        } else if level == .section, surface == .page {
            words.padding(.leading, 16).background(alignment: .leading) { RoundedRectangle(cornerRadius: 1.5).fill(Paper.named("line")).frame(width: 7).padding(.vertical, 2) }
        } else {
            words
        }
    }

    private var ink: Color {
        switch surface {
        case .plate: Paper.named("onPlate")
        case .paper: Paper.named("dark")
        default: Paper.ink
        }
    }
}

/// 議事録の見出し。黒い看板に、路線の色。isOnLine なら、左の路線に駅を描く。
struct StationHeading: View {
    var text: String
    var isOnLine: Bool

    var body: some View {
        Text(text).font(Look.shared.font(20, relativeTo: .title3)).foregroundStyle(Paper.named("onPlate"))
            .padding(.leading, 28).padding(.trailing, 20).padding(.vertical, 6)
            .background {
                StationPlate(radius: 5)
                    .overlay(alignment: .leading) { Paper.named(HeadingColor.name(text)).frame(width: 14) }
                    .clipShape(.rect(cornerRadius: 5))
            }
            .overlay(alignment: .leading) { if isOnLine { StationDot(size: 20).offset(x: StationHeading.gap - 10) } }
    }

    /// 見出しの左の端から、余白の路線のまん中まで（NotebookView の並べ方に合わせる）
    private static let gap: CGFloat = -13
}

/// 議事録の左の余白に引く、路線
struct StationMarginLine: View {
    var body: some View { Paper.named("line").frame(width: 6) }
}

/// 終わったかの印。青信号がともる。
struct StationCheck: View {
    var isOn: Bool
    @Environment(\.lookSurface) private var surface

    var body: some View {
        let edge: Color = surface == .paper ? Paper.named("dark") : Paper.ink
        ZStack {
            Circle().fill(isOn ? Paper.named("line") : Color.white.opacity(surface == .paper ? 0.55 : 0.08))
            Circle().strokeBorder(isOn ? Paper.named("lineDark") : edge, lineWidth: 2.6)
            CheckMark().trim(from: 0, to: isOn ? 1 : 0)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
                .padding(.horizontal, 7.5).padding(.top, 8).padding(.bottom, 6)
                .animation(Look.shared.moves ? .easeOut(duration: 0.25) : nil, value: isOn)
        }
        .frame(width: 28, height: 28)
        .shadow(color: Paper.named("lineLight").opacity(isOn ? 0.55 : 0), radius: 4)
    }
}

/// ねじで留めた、ほうろうの板
struct StationCard: ViewModifier {
    @Environment(\.lookIsBare) private var isBare

    func body(content: Content) -> some View {
        if isBare {
            content.background(Paper.card)
        } else {
            content
                .background {
                    RoundedRectangle(cornerRadius: 9).fill(LinearGradient(colors: [Paper.named("steelLight"), Paper.named("steelDark")], startPoint: .top, endPoint: .bottom))
                        .overlay { RoundedRectangle(cornerRadius: 7).fill(Paper.card).padding(2) }
                        .shadow(color: .black.opacity(0.16), radius: 5, y: 3)
                }
                .overlay { StationScrews() }
        }
    }
}

/// 四すみのねじ
private struct StationScrews: View {
    var body: some View {
        VStack {
            pair
            Spacer(minLength: 0)
            pair
        }
        .padding(5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var pair: some View {
        HStack {
            ArtImage("screw").frame(width: 8, height: 8)
            Spacer(minLength: 0)
            ArtImage("screw").frame(width: 8, height: 8)
        }
    }
}

private struct BareKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 囲みの中の囲みなので、縁を付けない
    var lookIsBare: Bool {
        get { self[BareKey.self] }
        set { self[BareKey.self] = newValue }
    }
}

/// 運行情報のお知らせ。上の帯の色は、中身ごとに変わる。
struct StationNotice: ViewModifier {
    var seed: Int

    func body(content: Content) -> some View {
        let colors = ["blue", "orange", "purple", "teal", "green"]
        content
            .padding(.top, 8)
            .background {
                VStack(spacing: 0) {
                    Paper.named(colors[abs(seed) % colors.count]).frame(height: 9)
                    Paper.card
                }
                .clipShape(.rect(cornerRadius: 8))
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
            }
    }
}

/// 画面の上か下の帯。下の帯は、ホームの端の黄色い線。
struct StationBar: View {
    var edge: VerticalEdge

    var body: some View {
        if edge == .bottom {
            Paper.card.overlay(alignment: .top) {
                VStack(spacing: 0) {
                    Paper.named("tactile").frame(height: 6)
                    Paper.named("concreteDark").frame(height: 1.5)
                }
            }
            .shadow(color: .black.opacity(0.14), radius: 5, y: -2)
        } else {
            Paper.card.overlay(alignment: .bottom) { Paper.named("line").frame(height: 3) }
        }
    }
}
