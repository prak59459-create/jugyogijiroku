import Foundation
import MinutesCore
import UIKit

/// キーを並べ、指の動きを読む。続けて速く打っても順番が入れ替わらないよう、すべての指をここで受ける。
final class KeysView: UIView {
    private enum Shift { case off, once, locked }

    private struct Press {
        var cap: KeyCap
        var start: CGPoint
        var direction = 0
    }

    /// 押されたキー。フリックは、選ばれた文字の .text にして渡す。
    var onPress: (Key.Action) -> Void = { _ in }
    private(set) var page = KeyboardPage.romaji
    /// 手書きの面で、字を書く所
    let pad = HandwritingPad()
    /// 変換の途中かどうかで変わる、空白と改行の文字
    private var titles = (space: "空白", enter: "改行")

    private var rows: [KeyboardLayout.Row] = []
    private var caps: [KeyCap] = []
    private var presses: [UITouch: Press] = [:]
    private var shift = Shift.off
    private var lastShift = Date.distantPast
    private var timer: Timer?
    private var ticks = 0
    /// フリックで選んでいる文字を、指に隠れない所に出す
    private let bubble = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        bubble.font = .systemFont(ofSize: 34)
        bubble.textAlignment = .center
        bubble.backgroundColor = .tintColor
        bubble.textColor = .white
        bubble.layer.cornerRadius = 12
        bubble.clipsToBounds = true
        bubble.isHidden = true
        addSubview(pad)
        show(.romaji)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func show(_ page: KeyboardPage) {
        self.page = page
        shift = .off
        stopRepeating()
        presses = [:]
        bubble.isHidden = true
        for cap in caps { cap.removeFromSuperview() }
        rows = KeyboardLayout.rows(page)
        caps = rows.flatMap(\.keys).map { KeyCap(key: $0) }
        for cap in caps { addSubview(cap) }
        addSubview(bubble)
        pad.isHidden = page != .hand
        pad.reset()
        for cap in caps where cap.key.action == .page(page) { cap.isSelected = true }
        updateTitles()
        setNeedsLayout()
    }

    func setTitles(space: String, enter: String) {
        guard titles != (space, enter) else { return }
        titles = (space, enter)
        updateTitles()
    }

    private func updateTitles() {
        for cap in caps {
            switch cap.key.action {
            case .space: cap.title = titles.space
            case .enter: cap.title = titles.enter
            case .shift:
                cap.isSelected = shift != .off
                cap.setSymbol(shift == .locked ? "capslock.fill" : shift == .once ? "shift.fill" : "shift")
            case .text(let text) where page == .letters: cap.title = shift == .off ? text : text.uppercased()
            default: break
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = bounds.height / CGFloat(max(rows.count, 1))
        let writing = CGSize(width: bounds.width * KeyboardLayout.handShare - 6, height: height * CGFloat(rows.count - 1) - 8)
        pad.frame = CGRect(x: 3, y: 4, width: max(writing.width, 0), height: max(writing.height, 0))
        var index = 0
        for (number, row) in rows.enumerated() {
            // フリックのキーは、広い画面でも指の届く幅にまとめる
            let width = page == .flick && number < rows.count - 1 ? min(bounds.width, 560) : bounds.width
            let unit = width / row.total
            var x = (bounds.width - width) / 2 + row.indent * unit
            for key in row.keys {
                caps[index].frame = CGRect(x: x, y: CGFloat(number) * height, width: key.width * unit, height: height)
                x += key.width * unit
                index += 1
            }
        }
    }

    // MARK: 指

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            // 前の指を離す前に次を押したら、前のキーを先に打つ
            for (other, press) in presses { finish(other, press) }
            let point = touch.location(in: self)
            guard let cap = self.cap(at: point) else { continue }
            presses[touch] = Press(cap: cap, start: point)
            cap.isPressed = true
            if case .flick = cap.key.action { showBubble(cap, 0) }
            if repeats(cap.key.action) {
                onPress(cap.key.action)
                startRepeating(cap.key.action)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard var press = presses[touch] else { continue }
            let point = touch.location(in: self)
            if case .flick(let texts) = press.cap.key.action {
                let direction = KeyboardLayout.direction(CGPoint(x: point.x - press.start.x, y: point.y - press.start.y))
                press.direction = direction < texts.count ? direction : 0
                showBubble(press.cap, press.direction)
            } else if let cap = self.cap(at: point), cap !== press.cap, isText(cap.key.action), isText(press.cap.key.action) {
                // 指がずれたら、今ある所のキーにする
                press.cap.isPressed = false
                cap.isPressed = true
                press.cap = cap
            }
            presses[touch] = press
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if let press = presses[touch] { finish(touch, press) }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { presses.removeValue(forKey: touch)?.cap.isPressed = false }
        stopRepeating()
        bubble.isHidden = true
    }

    private func finish(_ touch: UITouch, _ press: Press) {
        presses[touch] = nil
        press.cap.isPressed = false
        stopRepeating()
        bubble.isHidden = true
        let action = press.cap.key.action
        switch action {
        case .flick(let texts): onPress(.text(texts[press.direction]))
        case .shift: changeShift()
        case .text(let text) where page == .letters && shift != .off:
            onPress(.text(text.uppercased()))
            if shift == .once {
                shift = .off
                updateTitles()
            }
        case _ where repeats(action): break
        default: onPress(action)
        }
    }

    private func cap(at point: CGPoint) -> KeyCap? { caps.first { $0.frame.contains(point) } }

    private func isText(_ action: Key.Action) -> Bool {
        if case .text = action { return true }
        return false
    }

    /// 1 回押すと次の 1 文字だけ、続けて 2 回押すとずっと大文字になる
    private func changeShift() {
        let isDouble = Date().timeIntervalSince(lastShift) < 0.35
        lastShift = Date()
        shift = isDouble && shift == .once ? .locked : shift == .off ? .once : .off
        updateTitles()
    }

    private func showBubble(_ cap: KeyCap, _ direction: Int) {
        guard case .flick(let texts) = cap.key.action else { return }
        bubble.text = texts[direction]
        bubble.frame = CGRect(x: cap.frame.midX - 34, y: cap.frame.minY - 60, width: 68, height: 56)
        bubble.isHidden = false
    }

    // MARK: 押し続ける

    private func repeats(_ action: Key.Action) -> Bool { action == .delete || action == .left || action == .right }

    private func startRepeating(_ action: Key.Action) {
        stopRepeating()
        ticks = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(action) }
        }
    }

    private func tick(_ action: Key.Action) {
        ticks += 1
        if ticks > 5 { onPress(action) }
    }

    private func stopRepeating() {
        timer?.invalidate()
        timer = nil
    }
}

/// 1 つのキーの見た目
final class KeyCap: UIView {
    let key: Key
    private let face = UIView()
    private let label = UILabel()
    private let picture = UIImageView()

    var isPressed = false { didSet { updateColor() } }
    var isSelected = false { didSet { updateColor() } }

    var title: String {
        get { label.text ?? "" }
        set {
            label.text = newValue
            accessibilityLabel = newValue
        }
    }

    init(key: Key) {
        self.key = key
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        face.layer.cornerRadius = 8
        face.layer.shadowOpacity = 0.18
        face.layer.shadowRadius = 0
        face.layer.shadowOffset = CGSize(width: 0, height: 1)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        label.font = .systemFont(ofSize: isLetter ? 24 : 17)
        picture.contentMode = .center
        picture.tintColor = .label
        picture.preferredSymbolConfiguration = .init(pointSize: 19)
        for view in [face, label, picture] { addSubview(view) }

        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        accessibilityIdentifier = key.name
        if let symbol = key.symbol {
            setSymbol(symbol)
            accessibilityLabel = key.title
        } else {
            title = key.title
        }
        updateColor()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func setSymbol(_ name: String) { picture.image = UIImage(systemName: name) }

    override func layoutSubviews() {
        super.layoutSubviews()
        face.frame = bounds.insetBy(dx: 3, dy: 4)
        label.frame = face.frame.insetBy(dx: 4, dy: 2)
        picture.frame = face.frame
    }

    private var isLetter: Bool {
        switch key.action {
        case .text, .flick: true
        default: false
        }
    }

    private func updateColor() {
        if isPressed || isSelected {
            face.backgroundColor = UIColor.tintColor.withAlphaComponent(isPressed ? 0.45 : 0.25)
        } else {
            face.backgroundColor = isLetter ? KeyCap.light : KeyCap.dark
        }
    }

    private static let light = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
    private static let dark = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.28, alpha: 1) : UIColor(red: 0.72, green: 0.74, blue: 0.78, alpha: 1) }
}
