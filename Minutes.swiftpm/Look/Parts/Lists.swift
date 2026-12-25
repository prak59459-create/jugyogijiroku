import SwiftUI

/// 項目が並ぶ画面。Form と同じように使う。
public struct LookForm<Content: View>: View {
    var content: Content

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View { Form { content.lookRow() }.lookList() }
}

/// 一覧。List と同じように使う。
public struct LookList<Content: View>: View {
    var content: Content

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View { List { content.lookRow() }.lookList() }
}

extension LookList {
    public init<Items: RandomAccessCollection, Row: View>(_ items: Items, @ViewBuilder row: @escaping (Items.Element) -> Row)
    where Items.Element: Identifiable, Content == ForEach<Items, Items.Element.ID, Row> {
        self.init { ForEach(items, content: row) }
    }
}

/// 一覧の、見出しの付いたまとまり
public struct LookSection<Content: View>: View {
    var title: String
    var content: Content

    public init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View { Section { content } header: { LookCaption(title) } }
}

/// 一覧の、まとまりの見出し
public struct LookCaption: View {
    var text: String

    public init(_ text: String) { self.text = text }

    public var body: some View {
        Group {
            switch Look.shared.design {
            case .board: BoardCaption(text: text)
            case .note: NoteCaption(text: text)
            case .station: StationCaption(text: text)
            case .stars: StarsCaption(text: text)
            case .tape: Dymo(text: text, size: 13, style: .subheadline).padding(.bottom, 4)
            case .ink: InkCaption(text: text)
            default: Text(text).font(Look.shared.font(16, relativeTo: .subheadline)).foregroundStyle(Paper.faint)
            }
        }
        .textCase(nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits([.isHeader, .isStaticText])
    }
}

/// 一覧の 1 行の地
public struct LookRow: View {
    var isSelected: Bool

    public init(isSelected: Bool = false) { self.isSelected = isSelected }

    public var body: some View {
        // 線は、行の下の端に引く
        ZStack(alignment: .bottom) {
            Color.clear
            back
        }
    }

    @ViewBuilder private var back: some View {
        switch Look.shared.design {
        case .board: BoardRow(isSelected: isSelected)
        case .note: NoteRow(isSelected: isSelected)
        case .station: StationRow(isSelected: isSelected)
        case .stars: StarsRow(isSelected: isSelected)
        case .tape: TapeRow(isSelected: isSelected)
        case .ink: InkRow(isSelected: isSelected)
        default:
            if isSelected { Paper.accent.opacity(0.2) }
            Paper.rule.frame(height: 1)
        }
    }
}

extension View {
    /// 一覧の行を、デザインの行にする。行の間の線は、行の地に描いてある。
    public func lookRow(isSelected: Bool = false) -> some View {
        listRowBackground(LookRow(isSelected: isSelected)).listRowSeparator(.hidden)
    }

    /// まとまりの下の説明
    public func lookFoot() -> some View { font(.look(.footnote)).lineSpacing(2).lookFaint() }

    /// 一覧の地と字を、デザインのものにする
    public func lookList() -> some View {
        font(.look(.body)).toggleStyle(LookToggleStyle()).scrollContentBackground(.hidden).onBackdrop()
    }
}
