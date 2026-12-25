import MinutesArt
import SwiftUI

/// 録音している時間と、声の大きさ。デザインごとに組み合わせる。
public struct LookMeter: View {
    var text: String
    var level: Double
    var isRunning: Bool

    public init(text: String, level: Double, isRunning: Bool) {
        self.text = text
        self.level = level
        self.isRunning = isRunning
    }

    public var body: some View {
        switch Look.shared.design {
        case .stars: StarsMeter(level: level) { clock } wave: { wave }
        case .tape: TapeDeck(text: text, level: level, isRunning: isRunning) { drum in clock.environment(\.counterDrum, drum) }
        case .ink: InkMeter { clock } wave: { wave }
        default:
            VStack(spacing: 6) {
                clock
                wave
            }
        }
    }

    private var clock: LookClock { LookClock(text: text, isRunning: isRunning) }

    private var wave: some View {
        LookWave(level: level, isRunning: isRunning)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("音の大きさ")
            .accessibilityValue("\(Int(level * 100))%")
    }
}
