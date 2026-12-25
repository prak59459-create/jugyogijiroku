import SwiftUI

/// デザインごとのボタン
public struct LookButtonStyle: ButtonStyle {
    var isMain: Bool
    var color: Color?

    public func makeBody(configuration: Configuration) -> some View {
        LookButton(configuration: configuration, isMain: isMain, color: color)
    }
}

extension Paper {
    /// 塗りつぶしたボタンの上に載せる字と絵の色
    static func on(_ color: Color?) -> Color { color == Paper.record ? Paper.onRecord : Paper.onAccent }
}

private struct LookButton: View {
    var configuration: ButtonStyleConfiguration
    var isMain: Bool
    var color: Color?

    var body: some View {
        switch Look.shared.design {
        case .board: BoardButton(configuration: configuration, isMain: isMain, color: color)
        case .note: NoteButton(configuration: configuration, isMain: isMain, color: color)
        case .station: StationButton(configuration: configuration, isMain: isMain, color: color)
        case .stars: StarsButton(configuration: configuration, isMain: isMain, color: color)
        case .tape: TapeButton(configuration: configuration, isMain: isMain, color: color)
        case .ink: InkButton(configuration: configuration, isMain: isMain, color: color)
        default: PlainButton(configuration: configuration, isMain: isMain, color: color)
        }
    }
}

extension ButtonStyle where Self == LookButtonStyle {
    /// ふつうのボタン
    public static var look: LookButtonStyle { LookButtonStyle(isMain: false, color: nil) }
    /// いちばん押してほしいボタン
    public static var lookMain: LookButtonStyle { LookButtonStyle(isMain: true, color: nil) }

    public static func look(_ color: Color) -> LookButtonStyle { LookButtonStyle(isMain: false, color: color) }
    public static func lookMain(_ color: Color) -> LookButtonStyle { LookButtonStyle(isMain: true, color: color) }
}

private struct PlainButton: View {
    var configuration: ButtonStyleConfiguration
    var isMain: Bool
    var color: Color?
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let tint: Color = color ?? Paper.accent
        let ink: Color = isMain ? Paper.onAccent : tint
        let back: Color = isMain ? tint : tint.opacity(0.12)
        configuration.label
            .foregroundStyle(ink)
            .padding(.horizontal, 16).frame(minHeight: 38)
            .background(back, in: .capsule)
            .opacity(isEnabled ? configuration.isPressed ? 0.6 : 1 : 0.4)
    }
}
