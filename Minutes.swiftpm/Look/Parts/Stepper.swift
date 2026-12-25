import MinutesArt
import SwiftUI

/// 数を少しずつ変える行
public struct LookStepper: View {
    var title: String
    var icon: String?
    @Binding var value: Int
    var range: ClosedRange<Int>
    var step: Int

    public init(_ title: String, icon: String? = nil, value: Binding<Int>, in range: ClosedRange<Int>, step: Int = 1) {
        self.title = title
        self.icon = icon
        _value = value
        self.range = range
        self.step = step
    }

    public var body: some View {
        HStack(spacing: 10) {
            if let icon { LookLabel(title, icon: icon) } else { Text(title) }
            Spacer(minLength: 0)
            Button { value = max(value - step, range.lowerBound) } label: { LookIcon("minus") }
                .disabled(value <= range.lowerBound)
            Button { value = min(value + step, range.upperBound) } label: { LookIcon("plus") }
                .disabled(value >= range.upperBound)
        }
        .buttonStyle(.look)
        .buttonRepeatBehavior(.enabled)
        .accessibilityRepresentation { Stepper(title, value: $value, in: range, step: step) }
    }
}
