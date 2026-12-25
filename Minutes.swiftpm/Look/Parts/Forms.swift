import SwiftUI

/// 項目が並ぶ画面。Form と同じように使う。
public struct LookForm<Content: View>: View {
    var content: Content

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        Form { Group { content }.listRowBackground(LookRow()) }
            .scrollContentBackground(.hidden)
            .onBackdrop()
    }
}

/// 一覧の 1 行の地
public struct LookRow: View {
    var isSelected: Bool

    public init(isSelected: Bool = false) { self.isSelected = isSelected }

    public var body: some View {
        ZStack {
            Paper.card
            if isSelected { Paper.accent.opacity(0.2) }
        }
    }
}

extension View {
    /// 一覧の地を、デザインの地にする
    public func lookList() -> some View { scrollContentBackground(.hidden).onBackdrop() }
}

/// 何もない時の画面。ContentUnavailableView と同じように使う。
public struct LookEmpty<Actions: View>: View {
    var title: String
    var systemImage: String
    var description: Text?
    var actions: Actions

    public init(_ title: String, systemImage: String, description: Text? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
        self.actions = actions()
    }

    public var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 14) {
                LookPicture(LookPicture.name(for: systemImage), systemImage: systemImage)
                Text(title).font(Look.shared.font(24, relativeTo: .title2)).foregroundStyle(Paper.ink)
                if let description { description.font(.subheadline).foregroundStyle(Paper.faint) }
            }
            .accessibilityElement(children: .combine)
            actions
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension LookEmpty where Actions == EmptyView {
    public init(_ title: String, systemImage: String, description: Text? = nil) {
        self.init(title, systemImage: systemImage, description: description) { EmptyView() }
    }
}

/// 何もない時や、鍵がかかっている時の絵。デザインに絵がなければ SF Symbols を使う。
public struct LookPicture: View {
    var name: String
    var systemImage: String

    public init(_ name: String, systemImage: String) {
        self.name = name
        self.systemImage = systemImage
    }

    public var body: some View {
        Group {
            if ArtBook.has(Look.shared.design.rawValue, name) {
                ArtView(name).frame(maxWidth: 230, maxHeight: 190)
            } else {
                Image(systemName: systemImage).font(.system(size: 54)).foregroundStyle(Paper.faint)
            }
        }
        .accessibilityHidden(true)
    }

    /// SF Symbols の名前に合う絵
    static func name(for symbol: String) -> String {
        switch symbol {
        case "book", "book.closed", "waveform", "text.quote", "newspaper", "flag.checkered", "rectangle.split.2x1": "empty.minutes"
        case "checklist", "checkmark.circle": "empty.homework"
        case "magnifyingglass": "empty.search"
        case "character.book.closed", "list.bullet.rectangle", "rosette", "exclamationmark.bubble": "empty.study"
        case "lock", "lock.fill": "locked"
        default: ""
        }
    }
}
