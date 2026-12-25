import SwiftUI

/// 字を打つ所の地
public struct LookFieldBack: View {
    public init() {}

    public var body: some View {
        switch Look.shared.design {
        case .board:
            Chalk { rect in
                let y = rect.maxY - 3
                return [ChalkStroke(path: Rough.line(CGPoint(x: rect.minX + 2, y: y), CGPoint(x: rect.maxX - 2, y: y), 88), color: Paper.faint, width: 2)]
            }
        case .note: PenBox(color: Paper.faint, width: 1.3, radius: 11, seed: 8)
        case .station:
            RoundedRectangle(cornerRadius: 7).fill(Paper.card.shadow(.inner(color: .black.opacity(0.18), radius: 2, y: 1.5)))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Paper.named("steelDark"), lineWidth: 1.6) }
        case .stars: Notched(notch: 6).fill(Paper.card).overlay { Notched(notch: 6).stroke(Paper.margin, lineWidth: 1.3) }
        case .tape: TapeField()
        case .ink: InkField()
        default: RoundedRectangle(cornerRadius: 10).fill(Paper.card).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Paper.rule) }
        }
    }
}

extension View {
    /// 字を打つ所を、デザインの囲みで囲む
    public func lookField() -> some View {
        textFieldStyle(.plain).font(.look(.body)).padding(.horizontal, 14).padding(.vertical, 9).background { LookFieldBack() }
    }
}

/// 色の付いた小さな札。「テスト」や「大事」など。
public struct LookTag: View {
    var text: String
    var icon: String?
    /// 色の名前
    var color: String

    public init(_ text: String, icon: String? = nil, color: String) {
        self.text = text
        self.icon = icon
        self.color = color
    }

    public var body: some View {
        let ink: Color = Paper.over(color)
        HStack(spacing: 4) {
            if let icon { LookIcon(icon) }
            Text(text)
        }
        .font(.look(.caption).bold())
        .foregroundStyle(ink)
        .environment(\.lookIconColor, ink)
        .padding(.horizontal, 10).padding(.vertical, 3)
        .background { back }
    }

    @ViewBuilder private var back: some View {
        switch Look.shared.design {
        case .board: RoundedRectangle(cornerRadius: 6).fill(Paper.named(color)).mask { Grain(name: "chalk").overlay(Color.black.opacity(0.85)) }
        case .note: RoundedRectangle(cornerRadius: 4).fill(Paper.named(color))
        case .station:
            // 列車の種別の札
            RoundedRectangle(cornerRadius: 4).fill(Paper.named(color)).overlay { RoundedRectangle(cornerRadius: 2.5).strokeBorder(Paper.over(color).opacity(0.55), lineWidth: 1).padding(2) }
        case .stars: Notched(notch: 4.5).fill(Paper.named(color))
        case .tape: DymoBack(color: Paper.named(color))
        case .ink: SealShape(seed: text.count + 3, chips: 4).fill(Paper.named(color))
        default: Capsule().fill(Paper.named(color))
        }
    }
}

/// 押している間、へこむ丸いボタン。再生など、絵だけのもの。
public struct LookRoundStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View { RoundButton(configuration: configuration) }
}

private struct RoundButton: View {
    var configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.system(size: 21, weight: .semibold))
            .foregroundStyle(ink)
            .environment(\.lookIconColor, ink)
            .frame(width: 48, height: 48)
            .background { back }
            .contentShape(.circle)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.18), value: configuration.isPressed)
    }

    private var ink: Color {
        switch Look.shared.design {
        case .board: Paper.accent
        default: Paper.onAccent
        }
    }

    @ViewBuilder private var back: some View {
        switch Look.shared.design {
        case .board: Chalk { [ChalkStroke(path: Rough.loop($0.insetBy(dx: 2, dy: 2), 12), color: Paper.accent, width: 2.8)] }
        case .note: NoteSticker(color: Paper.accent, isPressed: configuration.isPressed)
        case .station:
            Circle().fill(LinearGradient(colors: [Paper.named("steelLight"), Paper.named("steelDark")], startPoint: .top, endPoint: .bottom))
                .overlay { Circle().fill(Paper.accent).overlay { Circle().fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .top, endPoint: .center)) }.padding(3) }
                .shadow(color: .black.opacity(configuration.isPressed ? 0.1 : 0.25), radius: 2, y: configuration.isPressed ? 0 : 2)
        case .stars: StarsDisc()
        case .tape: TapeRound(isPressed: configuration.isPressed)
        case .ink: InkRound()
        default: Circle().fill(Paper.accent)
        }
    }
}
