import SwiftUI

/// 上に並ぶ、ページの札
public struct StripLabel: View {
    var title: String
    var icon: String
    var isSelected: Bool
    var showsIcon: Bool

    public init(title: String, icon: String, isSelected: Bool, showsIcon: Bool) {
        self.title = title
        self.icon = icon
        self.isSelected = isSelected
        self.showsIcon = showsIcon
    }

    public var body: some View {
        switch Look.shared.design {
        case .board: board
        case .note: NoteTab(title: title, icon: icon, isSelected: isSelected, showsIcon: showsIcon)
        case .station: StationTab(title: title, icon: icon, isSelected: isSelected, showsIcon: showsIcon)
        case .stars: StarsTab(title: title, icon: icon, isSelected: isSelected, showsIcon: showsIcon)
        case .tape: TapeTab(title: title, icon: icon, isSelected: isSelected, showsIcon: showsIcon)
        case .ink: InkTab(title: title, icon: icon, isSelected: isSelected, showsIcon: showsIcon)
        default: plain
        }
    }

    private var board: some View {
        HStack(spacing: 7) {
            if showsIcon { ArtImage("icon." + icon).frame(width: 30, height: 30) }
            Text(title).font(Look.shared.font(19)).lineLimit(1).fixedSize()
        }
        .foregroundStyle(isSelected ? Paper.accent : Paper.ink)
        .padding(.horizontal, 17).frame(minHeight: 46)
        .background { if isSelected { ChalkWriting(seconds: 0.35) { [ChalkStroke(path: Rough.loop($0.insetBy(dx: 1, dy: 2), 5), color: Paper.accent, width: 3)] } } }
        .contentShape(.rect)
    }

    private var plain: some View {
        HStack(spacing: 6) {
            if showsIcon { LookIcon(icon) }
            Text(title).lineLimit(1).fixedSize()
        }
        .fontWeight(isSelected ? .semibold : .regular)
        .foregroundStyle(isSelected ? Paper.accent : Paper.ink)
        .padding(.horizontal, 16).frame(minHeight: 44)
        .background(isSelected ? Paper.accent.opacity(0.14) : Color.clear, in: .capsule)
        .contentShape(.capsule)
    }
}

/// 札を置く台
public struct StripShelf<Content: View>: View {
    var content: Content

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        switch Look.shared.design {
        case .board: content.padding(.horizontal, 8).frame(maxWidth: .infinity).padding(.vertical, 3)
        case .note: content.padding(.horizontal, 8).frame(maxWidth: .infinity).padding(.top, 2).padding(.bottom, NoteDesk.lip).background { NoteDesk().ignoresSafeArea(edges: .top) }
        case .station: StationShelf(content: content)
        case .stars: StarsShelf(content: content)
        case .tape: TapeShelf(content: content)
        case .ink: InkShelf(content: content)
        default: content.padding(.horizontal, 4).background(Paper.card, in: .rect(cornerRadius: 26)).frame(maxWidth: .infinity).padding(.vertical, 4)
        }
    }
}
