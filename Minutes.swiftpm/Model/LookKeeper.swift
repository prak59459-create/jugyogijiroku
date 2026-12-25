import MinutesCore
import MinutesLook
import SwiftUI
import UIKit

/// 設定、iPad の昼と夜、電池の様子を、見た目に伝える
@MainActor
final class LookKeeper {
    private unowned let model: AppModel
    /// iPad の昼と夜を見ている場所。アプリの昼夜は、この中の UIWindow に付けるので、ここには iPad の設定がそのまま届く。
    private weak var scene: UIWindowScene?
    /// 録音や処理の間に、画面を暗くしている
    var isDimmed = false {
        didSet { update() }
    }

    init(model: AppModel) {
        self.model = model
        for name in PowerState.changes + [UIAccessibility.reduceMotionStatusDidChangeNotification] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
        }
        addFonts()
        update()
    }

    func becameActive() {
        if scene == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            self.scene = scene
            _ = scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIWindowScene, _: UITraitCollection) in
                // ほかのアプリへ移ると、iPadOS が一覧の写真のために、昼と夜を切り替えて見せる
                if UIApplication.shared.applicationState != .background { self?.update() }
            }
        }
        update()
    }

    func update() {
        let look = Look.shared, settings = model.settings
        look.isStill = !settings.movesLook
        look.writesText = settings.writesText
        look.reducesMotion = UIAccessibility.isReduceMotionEnabled
        look.isResting = isDimmed || PowerState.shouldSave
        look.wear(settings.design, isNight: settings.tone == .auto ? isDark : settings.tone == .night)
        for window in scene?.windows ?? [] { window.wearTone() }
        dressBars()
    }

    /// 受け取ってある字体を、使えるようにする
    func addFonts() {
        for (design, part) in AppPart.fonts where !fonts.contains(design) {
            guard let file = model.parts[part] else { continue }
            fonts.insert(design)
            Look.shared.add(font: file)
        }
        dressBars()
    }

    // MARK: 画面の題

    /// 画面の題は UIKit が書くので、字体と色を渡す
    private func dressBars() {
        let look = Look.shared, ink = UIColor(Paper.ink), key = "\(look.design) \(look.isNight) \(fonts.count)"
        guard key != dressed else { return }
        dressed = key
        var large: [NSAttributedString.Key: Any] = [.foregroundColor: ink], small = large
        if let font = look.uiFont(34, relativeTo: .largeTitle) { large[.font] = font }
        if let font = look.uiFont(18, relativeTo: .headline) { small[.font] = font }
        UINavigationBar.appearance().largeTitleTextAttributes = large
        UINavigationBar.appearance().titleTextAttributes = small
        // もう出ている題は、上の指定では変わらない
        if let window = UIWindow.current { LookKeeper.dress(window, large, small) }
    }

    private static func dress(_ view: UIView, _ large: [NSAttributedString.Key: Any], _ small: [NSAttributedString.Key: Any]) {
        if let bar = view as? UINavigationBar {
            bar.largeTitleTextAttributes = large
            bar.titleTextAttributes = small
        }
        for child in view.subviews { dress(child, large, small) }
    }

    private var dressed = ""

    private var fonts: Set<String> = []

    /// iPad の設定が、暗い方になっている
    private var isDark: Bool { (scene?.traitCollection ?? UITraitCollection.current).userInterfaceStyle == .dark }
}

extension UIWindow {
    /// 日付や電池の字、iPad の部品も、今のデザインの明るさに合わせる
    func wearTone() {
        let style: UIUserInterfaceStyle = Look.shared.isDark ? .dark : .light
        if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
    }
}
