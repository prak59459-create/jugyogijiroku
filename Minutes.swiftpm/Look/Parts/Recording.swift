import MinutesArt
import SwiftUI

/// 録音している時間。1 文字ずつ、デザインの数字で描く。
public struct LookClock: View {
    var text: String
    var isRunning: Bool

    public init(text: String, isRunning: Bool) {
        self.text = text
        self.isRunning = isRunning
    }

    public var body: some View {
        Group {
            switch Look.shared.design {
            case .board: ArtDigits(text: text)
            case .note: ArtDigits(text: text, size: CGSize(width: 70, height: 122), colon: 42, spacing: 5)
            case .station: FlapClock(text: text)
            case .stars: StarsDigits(text: text)
            case .tape: TapeCounter(text: text)
            case .ink: InkClock(text: text)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isStaticText)
    }
}

/// 声の大きさ
public struct LookWave: View {
    var level: Double
    var isRunning: Bool

    public init(level: Double, isRunning: Bool) {
        self.level = level
        self.isRunning = isRunning
    }

    public var body: some View {
        switch Look.shared.design {
        case .board: BoardWave(level: level, isRunning: isRunning)
        case .note: NoteWave(level: level, isRunning: isRunning)
        case .station: CityWindow(level: level, isRunning: isRunning)
        case .stars: Corona(level: level, isRunning: isRunning)
        case .tape: NeedleMeter(kind: .average, level: level, isRunning: isRunning)
        case .ink: InkScape(level: level, isRunning: isRunning)
        }
    }
}

/// 録音中かどうか
public struct LookLamp: View {
    var text: String
    var isRunning: Bool

    public init(text: String, isRunning: Bool) {
        self.text = text
        self.isRunning = isRunning
    }

    public var body: some View {
        switch Look.shared.design {
        case .board, .note, .stars, .tape, .ink: ArtLamp(text: text, isRunning: isRunning)
        case .station: StationLamp(text: text, isRunning: isRunning)
        }
    }
}

/// 録音中に押す、大きな印のボタン。name は Mark.Kind の名前。
public struct MarkTileStyle: ButtonStyle {
    var name: String
    var label: String
    var count: Int

    public init(name: String, label: String, count: Int) {
        self.name = name
        self.label = label
        self.count = count
    }

    public func makeBody(configuration: Configuration) -> some View {
        MarkTile(name: name, label: label, count: count, isPressed: configuration.isPressed).contentShape(.rect)
    }
}

struct MarkTile: View {
    var name: String
    var label: String
    var count: Int
    var isPressed: Bool

    var body: some View {
        switch Look.shared.design {
        case .board: BoardMark(name: name, label: label, count: count, isPressed: isPressed)
        case .note: NoteMark(name: name, label: label, count: count, isPressed: isPressed)
        case .station: StationMark(name: name, label: label, count: count, isPressed: isPressed)
        case .stars: StarsMark(name: name, label: label, count: count, isPressed: isPressed)
        case .tape: TapeMark(name: name, label: label, count: count, isPressed: isPressed)
        case .ink: InkMark(name: name, label: label, count: count, isPressed: isPressed)
        }
    }
}
