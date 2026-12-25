import SwiftUI

/// 授業の中の、印を付けた所
public struct LessonPoint: Identifiable, Equatable {
    public var id: Int
    /// Mark.Kind の名前
    public var name: String
    /// 授業のどこか（0 から 1）
    public var place: Double

    public init(id: Int, name: String, place: Double) {
        self.id = id
        self.name = name
        self.place = place
    }
}

/// 授業のどこまで来たかと、付けた印。時計や路線に描く。
struct LessonCourse: Equatable {
    /// 時間割にない時は nil
    var progress: Double?
    var points: [LessonPoint] = []
    /// 科目の名前と、授業の長さ（分）
    var title = ""
    var minutes = 50
}

private struct CourseKey: EnvironmentKey {
    static let defaultValue = LessonCourse()
}

extension EnvironmentValues {
    var lookCourse: LessonCourse {
        get { self[CourseKey.self] }
        set { self[CourseKey.self] = newValue }
    }
}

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
