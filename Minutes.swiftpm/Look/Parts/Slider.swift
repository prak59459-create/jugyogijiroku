import SwiftUI

/// 再生の位置を選ぶ線。Slider と同じように使う。
public struct LookSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var label: String
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHeld = false

    public init(value: Binding<Double>, in range: ClosedRange<Double>, label: String) {
        _value = value
        self.range = range
        self.label = label
    }

    /// つまみが端で切れないように、左と右に空ける幅
    static let margin: CGFloat = 12

    public var body: some View {
        GeometryReader { place in
            let width = max(place.size.width - LookSlider.margin * 2, 1)
            SliderTrack(ratio: ratio, width: width, isHeld: isHeld)
                .padding(.horizontal, LookSlider.margin)
                .frame(width: place.size.width, height: place.size.height)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { move(to: ($0.location.x - LookSlider.margin) / width) }.onEnded { _ in isHeld = false })
        }
        .frame(height: 44)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityRepresentation { Slider(value: $value, in: range) { Text(label) } }
    }

    private var ratio: Double {
        let span = range.upperBound - range.lowerBound
        return span > 0 ? min(max((value - range.lowerBound) / span, 0), 1) : 0
    }

    private func move(to place: CGFloat) {
        guard isEnabled else { return }
        isHeld = true
        value = range.lowerBound + min(max(Double(place), 0), 1) * (range.upperBound - range.lowerBound)
    }
}

private struct SliderTrack: View {
    var ratio: Double
    var width: CGFloat
    var isHeld: Bool

    var body: some View {
        switch Look.shared.design {
        case .board: BoardSlider(ratio: ratio, width: width, isHeld: isHeld)
        case .note: NoteSlider(ratio: ratio, width: width, isHeld: isHeld)
        case .station: StationSlider(ratio: ratio, width: width, isHeld: isHeld)
        case .stars: StarsSlider(ratio: ratio, width: width, isHeld: isHeld)
        case .tape: TapeSlider(ratio: ratio, width: width, isHeld: isHeld)
        case .ink: InkSlider(ratio: ratio, width: width, isHeld: isHeld)
        default:
            ZStack(alignment: .leading) {
                Capsule().fill(Paper.rule).frame(height: 5)
                Capsule().fill(Paper.accent).frame(width: width * ratio, height: 5)
                Circle().fill(Paper.accent).frame(width: isHeld ? 28 : 22).offset(x: width * ratio - (isHeld ? 14 : 11))
            }
        }
    }
}
