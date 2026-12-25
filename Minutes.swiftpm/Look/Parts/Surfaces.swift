import SwiftUI

/// 画面の地
public struct Backdrop: View {
    public init() {}

    public var body: some View {
        Group {
            switch Look.shared.design {
            case .board: BoardBackdrop()
            case .note: NoteBackdrop()
            case .station: StationBackdrop()
            case .stars: StarsBackdrop()
            case .tape: TapeBackdrop()
            case .ink: InkBackdrop()
            default: Paper.page
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// 画面いっぱいに地を敷く
    public func onBackdrop() -> some View { background { Backdrop().ignoresSafeArea() } }

    /// 中身を囲む。seed が違うと、手描きの線の形が変わる。
    public func lookCard(seed: Int = 7) -> some View { modifier(CardStyle(seed: seed)) }

    /// 知らせを囲む
    public func lookNotice(seed: Int = 3) -> some View { modifier(NoticeStyle(seed: seed)) }

    /// 画面の上か下に出す帯
    public func lookBar(_ edge: VerticalEdge = .bottom) -> some View { modifier(BarStyle(edge: edge)) }

    /// 画面のいちばん外に付ける。字の色と、押せる所の色。
    public func wearsLook() -> some View { modifier(LookWearer()) }
}

private struct LookWearer: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.look(.body))
            .foregroundStyle(Paper.ink, Paper.faint)
            .tint(Paper.accent)
            .progressViewStyle(LookProgressStyle())
    }
}

private struct CardStyle: ViewModifier {
    var seed: Int

    func body(content: Content) -> some View {
        switch Look.shared.design {
        case .board: content.background(Paper.card.opacity(0.45)).chalkBox(Paper.faint, seed: seed)
        case .note: content.modifier(NoteCard(seed: seed))
        case .station: content.modifier(StationCard())
        case .stars: content.modifier(StarsCard())
        case .tape: content.modifier(TapeCard())
        case .ink: content.modifier(InkCard(seed: seed))
        default: content.background(Paper.card, in: .rect(cornerRadius: 14))
        }
    }
}

private struct BarStyle: ViewModifier {
    var edge: VerticalEdge

    func body(content: Content) -> some View {
        // 下の帯だけ、画面の端まで地を伸ばす。上の帯の上には、画面の題がある。
        let sides: Edge.Set = edge == .bottom ? [.horizontal, .bottom] : .horizontal
        content.background { back.ignoresSafeArea(edges: sides) }
    }

    @ViewBuilder private var back: some View {
        let inner: Alignment = edge == .bottom ? .top : .bottom
        switch Look.shared.design {
        case .board: Paper.card.overlay(alignment: inner) { BoardRule(isThick: true, seed: 401).padding(.horizontal, 10) }
        case .note: NoteBar(edge: edge)
        case .station: StationBar(edge: edge)
        case .stars: StarsBar(edge: edge)
        case .tape: TapeBar(edge: edge)
        case .ink: InkBar(edge: edge)
        default: Paper.card.overlay(alignment: inner) { Paper.rule.frame(height: 1) }
        }
    }
}

private struct NoticeStyle: ViewModifier {
    var seed: Int

    func body(content: Content) -> some View {
        switch Look.shared.design {
        case .board: content.padding(16).modifier(BoardPaper(seed: seed))
        case .note: content.padding(16).modifier(NoteNotice(seed: seed))
        case .station: content.padding(16).modifier(StationNotice(seed: seed))
        case .stars: content.padding(18).modifier(StarsNotice())
        case .tape: content.padding(18).modifier(TapeNotice())
        case .ink: content.padding(20).modifier(InkNotice(seed: seed))
        default: content.padding(16).background(Paper.card, in: .rect(cornerRadius: 14))
        }
    }
}

/// 見出し
public struct LookTitle: View {
    public enum Level: Sendable {
        case page, section, item
    }

    var text: String
    var level: Level

    public init(_ text: String, _ level: Level = .section) {
        self.text = text
        self.level = level
    }

    public var body: some View {
        let size: CGFloat = level == .page ? 34 : level == .section ? 26 : 20
        let style: Font.TextStyle = level == .page ? .largeTitle : level == .section ? .title2 : .headline
        Group {
            switch Look.shared.design {
            case .board: BoardTitle(text: text, size: size, style: style)
            case .note: NoteTitle(text: text, level: level, size: size, style: style)
            case .station: StationTitle(text: text, level: level, size: size, style: style)
            case .stars: StarsTitle(text: text, level: level, size: size, style: style)
            case .tape: TapeTitle(text: text, level: level, size: size, style: style)
            case .ink: InkTitle(text: text, level: level, size: size, style: style)
            default: Text(text).font(Look.shared.font(size, relativeTo: style)).foregroundStyle(Paper.ink)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits([.isHeader, .isStaticText])
    }
}

/// 終わったかの印
public struct LookCheck: View {
    var isOn: Bool

    public init(isOn: Bool) { self.isOn = isOn }

    public var body: some View {
        switch Look.shared.design {
        case .board: BoardCheck(isOn: isOn)
        case .note: NoteCheck(isOn: isOn)
        case .station: StationCheck(isOn: isOn)
        case .stars: StarsCheck(isOn: isOn)
        case .tape: TapeCheck(isOn: isOn)
        case .ink: InkCheck(isOn: isOn)
        default: Image(systemName: isOn ? "checkmark.circle.fill" : "circle").foregroundStyle(isOn ? Paper.accent : Paper.faint)
        }
    }
}
