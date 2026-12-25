import SwiftUI

/// 議事録の中の、項目の見出し
public struct LookHeading: View {
    var text: String
    /// 左に LookMargin の線がある所
    var isOnMargin: Bool

    public init(_ text: String, isOnMargin: Bool = false) {
        self.text = text
        self.isOnMargin = isOnMargin
    }

    public var body: some View {
        Group {
            switch Look.shared.design {
            case .board: BoardHeading(text: text)
            case .note: NoteHeading(text: text)
            case .station: StationHeading(text: text, isOnLine: isOnMargin)
            case .stars: StarsHeading(text: text, isOnLine: isOnMargin)
            case .tape: TapeHeading(text: text, isOnLine: isOnMargin)
            case .ink: InkHeading(text: text, isOnLine: isOnMargin)
            default: Text(text).font(Look.shared.font(20, relativeTo: .title3))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits([.isHeader, .isStaticText])
    }
}

/// 議事録のページの、左の余白との境の線
public struct LookMargin: View {
    public init() {}

    public var body: some View {
        Group {
            switch Look.shared.design {
            case .board:
                Chalk { rect in [ChalkStroke(path: Rough.line(CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.midX, y: rect.maxY), 61), color: Paper.margin, width: 2.4)] }
                    .frame(width: 2)
            case .note: NoteMarginLine()
            case .station: StationMarginLine()
            case .stars: StarsMarginLine()
            case .tape: TapeMarginLine()
            case .ink: InkMarginLine()
            default: Rectangle().fill(Paper.margin).frame(width: 1.5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 続けて録った日数
public struct LookStreak: View {
    var days: Int

    public init(days: Int) { self.days = days }

    public var body: some View {
        switch Look.shared.design {
        case .board:
            HStack(spacing: 10) {
                Text("続けて").font(Look.shared.font(17)).foregroundStyle(Paper.faint)
                BoardTally(count: days).frame(height: 30)
                if days <= 20 { Text("\(days)日").font(Look.shared.font(17)).foregroundStyle(Paper.faint) } else { Text("日").font(Look.shared.font(17)).foregroundStyle(Paper.faint) }
            }
            .contentShape(.rect)
        case .note:
            HStack(spacing: 6) {
                ArtImage("icon.flame.fill").frame(width: 28, height: 28)
                Text("\(days)日続けて録音").font(Look.shared.font(17)).foregroundStyle(Paper.faint)
            }
            .contentShape(.rect)
        case .station: StationStreak(days: days)
        case .stars: StarsStreak(days: days)
        case .tape: TapeStreak(days: days)
        case .ink: InkStreak(days: days)
        default:
            Label("\(days)日", systemImage: "flame.fill").foregroundStyle(Paper.accent)
        }
    }
}

/// 進み具合。割合が分からない時は、回る絵を出す。
public struct LookProgressStyle: ProgressViewStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        if let ratio = configuration.fractionCompleted {
            VStack(alignment: .leading, spacing: 6) {
                configuration.label
                LookProgressLine(ratio: ratio)
            }
        } else {
            HStack(spacing: 10) {
                LookSpinner()
                configuration.label
            }
        }
    }
}

private struct LookProgressLine: View {
    var ratio: Double
    @Environment(\.lookSurface) private var surface

    var body: some View {
        Group {
            switch Look.shared.design {
            case .board where surface == .page:
                Chalk { rect in
                    let start = CGPoint(x: rect.minX, y: rect.midY), end = CGPoint(x: rect.maxX, y: rect.midY)
                    let here = CGPoint(x: rect.minX + rect.width * max(ratio, 0.01), y: rect.midY)
                    return [
                        ChalkStroke(path: Rough.line(start, end, 28), color: Paper.faint, width: 2),
                        ChalkStroke(path: Rough.line(start, here, 29), color: Paper.accent, width: 6),
                    ]
                }
                .frame(height: 10)
            case .note where surface == .page: NotePencilBar(ratio: ratio)
            case .station where surface == .page: StationProgress(ratio: ratio)
            case .stars where surface == .page: StarsProgress(ratio: ratio)
            case .tape where surface == .page: TapeProgress(ratio: ratio)
            case .ink where surface == .page: InkProgress(ratio: ratio)
            default:
                GeometryReader { place in
                    Capsule().fill(Paper.rule).overlay(alignment: .leading) {
                        Capsule().fill(surface == .paper ? Paper.named("paperAccent") : Paper.accent).frame(width: place.size.width * min(max(ratio, 0), 1))
                    }
                }
                .frame(height: 6)
            }
        }
        .animation(.easeOut(duration: 0.3), value: ratio)
    }
}

/// 待っている間に回る絵
public struct LookSpinner: View {
    public init() {}

    public var body: some View {
        if Look.shared.moves, ArtBook.has(Look.shared.design.rawValue, "spinner") {
            ArtView("spinner").frame(width: 28, height: 28).accessibilityHidden(true)
        } else {
            ProgressView().progressViewStyle(.circular)
        }
    }
}
