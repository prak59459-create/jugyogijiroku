import LocalAuthentication
import MinutesCore
import Observation
import SwiftUI
import UIKit

/// アプリ全体の鍵と、授業ごとの鍵。Touch ID か、iPad のパスコードで開く。
@MainActor @Observable
public final class AppLock {
    public private(set) var isLocked = false
    /// この起動の間に開けた、鍵のかかった授業
    public private(set) var opened: Set<String> = []
    /// 前面に戻った時に、すぐに確かめる。やめた後は、「開く」を押すまで待つ。
    @ObservationIgnored private var asksSoon = false
    @ObservationIgnored private var isAsking = false
    /// シートなども隠すために、いちばん上に重ねる
    @ObservationIgnored private var cover: UIWindow?

    /// アプリを開いた時と、離れた時に、鍵をかける
    public func lock() {
        isLocked = true
        asksSoon = true
        show()
    }

    /// 裏に回った時は、授業の鍵もかけ直す
    public func left() { opened = [] }

    func returned() {
        guard isLocked else { return }
        show()
        guard asksSoon else { return }
        asksSoon = false
        Task { await unlock() }
    }

    func unlock() async {
        guard isLocked else { return }
        let isOpen = await ask("授業議事録を開きます。")
        guard isOpen else { return }
        isLocked = false
        cover?.isHidden = true
        cover = nil
    }

    public func open(_ id: String) async {
        let isOpen = await ask("鍵のかかった授業を開きます。")
        if isOpen { opened.insert(id) }
    }

    private func ask(_ reason: String) async -> Bool {
        guard !isAsking else { return false }
        isAsking = true
        defer { isAsking = false }
        let context = LAContext()
        // パスコードも付けていない iPad では確かめようがないので、そのまま開く
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return true }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    private func show() {
        guard cover == nil, let scene = UIWindow.current?.windowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.wearTone()
        window.windowLevel = UIWindow.Level.alert + 1
        window.rootViewController = UIHostingController(rootView: LockCover(lock: self))
        window.isHidden = false
        cover = window
    }
}

extension AppModel {
    /// 鍵のかかった授業の、題名の代わり
    static let shutTitle = "鍵のかかった授業"

    /// 鍵がかかっていて、まだ開けていない授業
    public func isShut(_ id: String) -> Bool { extras[id].locked == true && !lock.opened.contains(id) }

    /// 鍵のかかっていない議事録。探したり集めたりする時は、ここから見る。
    public var readableMinutes: [Minutes] { library.minutes.values.filter { !isShut($0.id) } }

    /// 鍵のかかっていない授業のカード
    public var readableCards: [Card] {
        let shut = Set(extras.items.keys.filter { isShut($0) })
        return shut.isEmpty ? Array(study.data.cards.values) : study.data.cards.values.filter { !shut.contains($0.minutesId) }
    }

    /// 今日の復習に出すカード
    public func cardsForToday(_ today: Day) -> [Card] {
        ReviewPlan.today(readableCards, dates: library.minutes.mapValues(\.date), on: today, new: settings.newCards)
    }

    /// 画面に出す題名。鍵がかかっていれば、題名も隠す。
    public func title(of minutes: Minutes) -> String { isShut(minutes.id) ? AppModel.shutTitle : minutes.title.isEmpty ? "（題名なし）" : minutes.title }

    public func setLocked(_ id: String, _ isLocked: Bool) {
        attempt { try extras.change(id) { $0.locked = isLocked ? true : nil } }
    }
}
