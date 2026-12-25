import MinutesCore
import MinutesModel
import MinutesNotebook
import SwiftUI
import UIKit

/// 上に並べたボタンで切り替える、5 つのページ。
/// iPadOS のタブの帯は、ほかのページを開いたまま文字の大きさを変えると、並べ直しが終わらずにアプリごと固まることがあったので、自分で並べる。
struct PagesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            PageStrip(selected: model.screen) { model.screen = $0 }
            PageHost(screen: model.screen, model: model).ignoresSafeArea(.container, edges: .bottom)
        }
        .background(Paper.page, ignoresSafeAreaEdges: .all)
    }
}

extension AppModel.Screen {
    var title: String {
        switch self {
        case .today: "今日"
        case .minutes: "議事録"
        case .study: "勉強"
        case .homework: "宿題"
        case .settings: "設定"
        }
    }

    var symbol: String {
        switch self {
        case .today: "calendar"
        case .minutes: "book"
        case .study: "graduationcap"
        case .homework: "checklist"
        case .settings: "gearshape"
        }
    }
}

private struct PageStrip: View {
    var selected: AppModel.Screen
    var choose: (AppModel.Screen) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // 文字を大きくしている時は、絵を省いて、名前が入るようにする。それでも入らなければ、2 行になる。
        WrapLayout(spacing: 4, isCentered: true) {
            ForEach(AppModel.Screen.allCases, id: \.self) { page in
                PageButton(page: page, isSelected: page == selected, showsSymbol: !typeSize.isAccessibilitySize) { choose(page) }
            }
        }
        .padding(.horizontal, 4)
        .background(Paper.card, in: .rect(cornerRadius: 26))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }
}

private struct PageButton: View {
    let page: AppModel.Screen
    let isSelected: Bool
    let showsSymbol: Bool
    let action: () -> Void

    var body: some View {
        let traits: AccessibilityTraits = isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits()
        Button(action: action) { label }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityLabel(page.title)
            .accessibilityIdentifier("page-\(page)")
            .accessibilityAddTraits(traits)
    }

    private var label: some View {
        let font: Font = Font.body.weight(isSelected ? Font.Weight.semibold : Font.Weight.regular)
        let ink: Color = isSelected ? Color.accentColor : Paper.ink
        let back: Color = isSelected ? Color.accentColor.opacity(0.14) : Color.clear
        return HStack(spacing: 6) {
            if showsSymbol { Image(systemName: page.symbol).accessibilityHidden(true) }
            Text(page.title).lineLimit(1).fixedSize()
        }
        .font(font)
        .foregroundStyle(ink)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(back, in: .capsule)
        .contentShape(.capsule)
    }
}

/// 選んだページだけを画面に出す。ほかのページは、開いていた所や書きかけのまま残しておく。
private struct PageHost: UIViewControllerRepresentable {
    var screen: AppModel.Screen
    var model: AppModel

    func makeUIViewController(context: Context) -> PageController { PageController(model: model) }
    func updateUIViewController(_ controller: PageController, context: Context) { controller.show(screen) }
}

private final class PageController: UIViewController {
    private let model: AppModel
    private var pages: [AppModel.Screen: UIViewController] = [:]
    private var current: UIViewController?

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func show(_ screen: AppModel.Screen) {
        let page = pages[screen] ?? UIHostingController(rootView: AnyView(PageContent(screen: screen).environment(model)))
        pages[screen] = page
        guard page !== current else { return }
        if let current {
            current.view.endEditing(true)
            current.willMove(toParent: nil)
            current.view.removeFromSuperview()
            current.removeFromParent()
        }
        current = page
        addChild(page)
        page.view.frame = view.bounds
        page.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(page.view)
        page.didMove(toParent: self)
    }

    override var childForStatusBarStyle: UIViewController? { current }
}

private struct PageContent: View {
    var screen: AppModel.Screen

    var body: some View {
        switch screen {
        case .today: TodayView()
        case .minutes: MinutesListView()
        case .study: StudyView()
        case .homework: HomeworkView()
        case .settings: SettingsView()
        }
    }
}
