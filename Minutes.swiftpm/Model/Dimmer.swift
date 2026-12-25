import MinutesCore
import UIKit

/// 録音や処理の間、しばらく触らなければ画面を真っ暗にして、電池を節約する。触ると戻る。
@MainActor
final class Dimmer {
    private unowned let model: AppModel
    private let watcher = TouchWatcher()
    private let cover = DimCover()
    private var timer: Timer?
    private var lastTouch = Date()
    private var isDimmed = false
    /// 暗い画面に 1 回触った後、続けてもう 1 回触るかを待っている
    private var secondTouch: Task<Void, Never>?
    /// 暗い画面に、少しの間だけ出す文
    private var message: (text: String, until: Date)?

    init(model: AppModel) {
        self.model = model
        watcher.onTouch = { [weak self] in self?.touchedScreen() }
        KeepAwake.onChange = { [weak self] in self?.update() }
        // 外付けのキーボードで打っている時は、画面に触らない
        for name in [UITextView.textDidChangeNotification, UITextField.textDidChangeNotification] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.touched() }
            }
        }
    }

    /// 最後に触ってからの秒数
    var idle: TimeInterval { Date().timeIntervalSince(lastTouch) }

    private func touched() {
        lastTouch = Date()
        brighten()
    }

    /// 録音中の暗い画面では、続けて 2 回触ると、画面を明るくせずに大事な所の印を付ける。1 回なら明るくする。
    private func touchedScreen() {
        guard isDimmed, model.recorder.state == .recording else { return touched() }
        lastTouch = Date()
        if let secondTouch {
            secondTouch.cancel()
            self.secondTouch = nil
            model.recorder.mark()
            message = ("大事な所の印を付けました（\(model.recorder.count(of: .important))）", Date().addingTimeInterval(2))
            tick()
        } else {
            secondTouch = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled { self?.brighten() }
            }
        }
    }

    func becameActive() {
        lastTouch = Date()
        // 暗いままアプリが終わっていたら、元の明るさに戻す
        if !isDimmed { restoreBrightness() }
        update()
    }

    // MARK: 暗くする時を待つ

    /// 録音や処理の始まりと終わり、設定が変わった時に呼ぶ
    func update() {
        // 暗くした後は、処理が終わっても触るまでそのままにする。明るくすると、自動ロックまでの電池が無駄になる。
        guard !isDimmed else { return }
        timer?.invalidate()
        timer = nil
        guard let window = UIWindow.current else { return }
        watcher.watch(window)
        guard KeepAwake.isOn, model.settings.dimsWhenIdle else { return }
        timer = Timer.scheduledTimer(withTimeInterval: max(10, delay - idle), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
    }

    /// 処理の間は議事録を読んでいるかもしれないので、長めに待つ。声が小さい時の知らせは、暗い画面にも出す。
    private var delay: TimeInterval { model.recorder.isActive ? 60 : 180 }

    private func check() {
        // 鍵の画面を暗くすると、開け方が分からなくなる
        if idle >= delay, !model.lock.isLocked, let window = UIWindow.current, fillsScreen(window) { dim(window) } else { update() }
    }

    /// 画面を分けて、ほかのアプリを使っている時は暗くしない
    private func fillsScreen(_ window: UIWindow) -> Bool {
        guard let scene = window.windowScene, scene.activationState == .foregroundActive else { return false }
        let screen = scene.screen.bounds
        return window.bounds.width * window.bounds.height > screen.width * screen.height * 0.8
    }

    // MARK: 暗くする

    private func dim(_ window: UIWindow) {
        isDimmed = true
        if let screen = window.windowScene?.screen { UserDefaults.standard.set(Double(screen.brightness), forKey: Dimmer.brightness) }
        cover.show(in: window)
        tick()
        model.recorder.setDimmed(true)
        model.look.isDimmed = true
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        cover.text = status
        // 後から出た画面に隠れないようにする
        cover.superview?.bringSubviewToFront(cover)
        KeepAwake.bringToFront()
        // 明るさの自動調節で、明るくなることがある
        if let screen = cover.window?.windowScene?.screen, screen.brightness > 0 { screen.brightness = 0 }
    }

    /// 元に戻す。アプリが前面でなくなる時にも呼ぶ。
    func brighten() {
        secondTouch?.cancel()
        secondTouch = nil
        guard isDimmed else { return }
        isDimmed = false
        message = nil
        cover.removeFromSuperview()
        restoreBrightness()
        model.recorder.setDimmed(false)
        model.look.isDimmed = false
        update()
    }

    /// 暗くする前の明るさ。途中でアプリが終わっても戻せるように、残しておく。
    private static let brightness = "brightness"

    private func restoreBrightness() {
        guard let value = UserDefaults.standard.object(forKey: Dimmer.brightness) as? Double, let screen = UIWindow.current?.windowScene?.screen else { return }
        screen.brightness = CGFloat(value)
        UserDefaults.standard.removeObject(forKey: Dimmer.brightness)
    }

    private var status: String {
        if let message, message.until > Date() { return message.text }
        let recorder = model.recorder
        if recorder.isActive {
            let lines = ["\(recorder.label) \(Clock.text(recorder.seconds))", recorder.problem ?? recorder.warning].compactMap { $0 }
            return (lines + ["2 回続けて触ると、大事な所の印を付けます"]).joined(separator: "\n")
        }
        if let activity = model.processor.activity { return activity.label }
        if let slot = model.bell.waiting { return "\(Timetable.time(slot.period.start)) からの\(slot.subject)を待っています" }
        return KeepAwake.isOn ? "処理しています" : "終わりました"
    }
}

/// どこかに触ったことだけを知る。タッチは受け取らないので、ほかの操作の邪魔をしない。
@MainActor
private final class TouchWatcher: NSObject, UIGestureRecognizerDelegate {
    var onTouch: () -> Void = {}
    private let recognizer = UITapGestureRecognizer()

    func watch(_ window: UIWindow) {
        guard recognizer.view !== window else { return }
        recognizer.delegate = self
        window.addGestureRecognizer(recognizer)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        onTouch()
        return false
    }
}

/// 画面全体を覆う黒い幕。戻すために触った時に、下にあるボタンを押さないようにもする。
private final class DimCover: UIView {
    private let label = UILabel()

    var text = "" {
        didSet {
            guard text != oldValue else { return }
            label.text = "\(text)\n触ると戻ります"
            accessibilityLabel = label.text
        }
    }

    init() {
        super.init(frame: .zero)
        backgroundColor = .black
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        label.font = .monospacedDigitSystemFont(ofSize: 26, weight: .regular)
        label.textColor = .lightGray
        label.textAlignment = .center
        label.numberOfLines = 0
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(label)
        isAccessibilityElement = true
        accessibilityViewIsModal = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func show(in window: UIWindow) {
        frame = window.bounds
        label.frame = bounds.insetBy(dx: 40, dy: 40)
        window.addSubview(self)
        alpha = 0
        UIView.animate(withDuration: 0.5) { self.alpha = 1 }
    }
}
