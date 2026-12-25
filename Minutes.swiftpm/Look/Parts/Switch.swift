import SwiftUI

/// 入れるか切るかのスイッチ。行のどこを押しても切り替わる。
public struct LookToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View { LookSwitchRow(configuration: configuration) }
}

private struct LookSwitchRow: View {
    var configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) { configuration.label }
                Spacer(minLength: 0)
                LookSwitch(isOn: configuration.isOn).opacity(isEnabled ? 1 : 0.4)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

/// スイッチの絵
struct LookSwitch: View {
    var isOn: Bool

    var body: some View {
        Group {
            switch Look.shared.design {
            case .board: BoardSwitch(isOn: isOn)
            case .note: NoteSwitch(isOn: isOn)
            case .station: StationSwitch(isOn: isOn)
            case .stars: StarsSwitch(isOn: isOn)
            case .tape: TapeSwitch(isOn: isOn)
            case .ink: InkSwitch(isOn: isOn)
            default:
                let back: Color = isOn ? Paper.accent : Paper.rule
                Capsule().fill(back).overlay { Circle().fill(Paper.card).padding(3).frame(maxWidth: .infinity, alignment: isOn ? .trailing : .leading) }
            }
        }
        .frame(width: 58, height: 32)
        .animation(Look.shared.moves ? .spring(duration: 0.28, bounce: 0.3) : nil, value: isOn)
        .accessibilityHidden(true)
    }
}
