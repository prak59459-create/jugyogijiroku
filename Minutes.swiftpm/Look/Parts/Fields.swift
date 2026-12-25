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
        default: Circle().fill(Paper.accent)
        }
    }
}
