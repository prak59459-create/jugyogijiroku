import MinutesLook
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
        .onBackdrop()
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
}

private struct PageStrip: View {
    var selected: AppModel.Screen
    var choose: (AppModel.Screen) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // 文字を大きくしている時は、絵を省いて、名前が入るようにする。それでも入らなければ、2 行になる。
        StripShelf {
            WrapLayout(spacing: 4, isCentered: true) {
                ForEach(AppModel.Screen.allCases, id: \.self) { page in
                    PageButton(page: page, isSelected: page == selected, showsSymbol: !typeSize.isAccessibilitySize) { choose(page) }
                }
            }
        }
    }
}

private struct PageButton: View {
    let page: AppModel.Screen
    let isSelected: Bool
    let showsSymbol: Bool
    let action: () -> Void

    var body: some View {
        let traits: AccessibilityTraits = isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits()
        Button(action: action) { StripLabel(title: page.title, icon: page.rawValue, isSelected: isSelected, showsIcon: showsSymbol) }
            .buttonStyle(.plain)
            .hoverEffect()
            .accessibilityLabel(page.title)
            .accessibilityIdentifier("page-\(page)")
            .accessibilityAddTraits(traits)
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
    private var shown = AppModel.Screen.today

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func show(_ screen: AppModel.Screen) {
        let page = pages[screen] ?? UIHostingController(rootView: AnyView(PageContent(screen: screen).environment(model)))
        pages[screen] = page
        guard page !== current else { return }
        // 前のページの写真を残しておき、その上で次のページを見せる
        let picture = current.flatMap { PageTurn.photograph($0.view) }, order = AppModel.Screen.allCases
        let isForward = (order.firstIndex(of: screen) ?? 0) > (order.firstIndex(of: shown) ?? 0)
        shown = screen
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
        page.view.backgroundColor = .clear
        if let picture { view.addSubview(picture) }
        view.addSubview(page.view)
        page.didMove(toParent: self)
        if let picture { PageTurn.run(to: page.view, over: picture, forward: isForward) }
    }

    override var childForStatusBarStyle: UIViewController? { current }
}

private struct PageContent: View {
    var screen: AppModel.Screen

    var body: some View {
        // 外の画面の字や色は、UIKit をはさむと届かない
        page.wearsLook()
    }

    @ViewBuilder private var page: some View {
        switch screen {
        case .today: TodayView()
        case .minutes: MinutesListView()
        case .study: StudyView()
        case .homework: HomeworkView()
        case .settings: SettingsView()
        }
    }
}
