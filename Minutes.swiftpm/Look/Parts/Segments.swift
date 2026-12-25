import SwiftUI

/// 2 つか 3 つから 1 つを選ぶ
public struct LookSegments<Value: Hashable>: View {
    var label: String
    var choices: [(value: Value, title: String)]
    @Binding var selection: Value

    public init(label: String, choices: [(Value, String)], selection: Binding<Value>) {
        self.label = label
        self.choices = choices.map { (value: $0.0, title: $0.1) }
        _selection = selection
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(choices, id: \.value) { choice in
                let isOn = choice.value == selection
                Button { selection = choice.value } label: { Segment(title: choice.title, isOn: isOn) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? AccessibilityTraits.isSelected : AccessibilityTraits())
            }
        }
        .padding(3)
        .background { shelf }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    @ViewBuilder private var shelf: some View {
        switch Look.shared.design {
        case .board, .note, .ink: EmptyView()
        case .stars: Notched(notch: 8).stroke(Paper.margin, lineWidth: 1.3)
        case .tape: KeySlot(radius: 8)
        case .station: RoundedRectangle(cornerRadius: 8).fill(Paper.named("plate")).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.18), lineWidth: 1) }
        default: Capsule().fill(Paper.rule.opacity(0.5))
        }
    }
}

private struct Segment: View {
    var title: String
    var isOn: Bool

    var body: some View {
        switch Look.shared.design {
        case .board:
            Text(title).font(Look.shared.font(18)).foregroundStyle(isOn ? Paper.accent : Paper.faint)
                .padding(.horizontal, 16).frame(minHeight: 40)
                .background { if isOn { ChalkWriting(seconds: 0.25) { [ChalkStroke(path: Rough.loop($0.insetBy(dx: 1, dy: 2), 15), color: Paper.accent, width: 2.6)] } } }
                .contentShape(.rect)
        case .note:
            Text(title).font(Look.shared.font(18)).foregroundStyle(isOn ? Paper.ink : Paper.faint)
                .padding(.horizontal, 18).frame(minHeight: 40)
                .background { if isOn { PenBox(seed: 4) } }
                .contentShape(.rect)
        case .station:
            Text(title).font(Look.shared.font(16.5)).foregroundStyle(Paper.named(isOn ? "onSign" : "onPlate"))
                .padding(.horizontal, 16).frame(minHeight: 38)
                .background { if isOn { RoundedRectangle(cornerRadius: 5.5).fill(Paper.named("sign")) } }
                .contentShape(.rect)
        case .stars:
            Text(title).font(Look.shared.font(17)).foregroundStyle(isOn ? Paper.onAccent : Paper.ink)
                .padding(.horizontal, 17).frame(minHeight: 38)
                .background { if isOn { Notched(notch: 6.5).fill(Paper.accent) } }
                .contentShape(.rect)
        case .tape: TapeSegment(title: title, isOn: isOn)
        case .ink: InkSegment(title: title, isOn: isOn)
        default:
            Text(title).fontWeight(isOn ? .semibold : .regular).foregroundStyle(isOn ? Paper.onAccent : Paper.ink)
                .padding(.horizontal, 16).frame(minHeight: 36)
                .background(isOn ? Paper.accent : Color.clear, in: .capsule)
                .contentShape(.capsule)
        }
    }
}
