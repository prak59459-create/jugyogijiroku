import Foundation
import MinutesCore
import UIKit

/// 変換の候補と、キー
final class KeyboardView: UIView {
    static let height: CGFloat = stripHeight + keysHeight
    private static let stripHeight: CGFloat = 48
    private static let keysHeight: CGFloat = 270

    let strip = CandidateStrip()
    let keys = KeysView()
    /// 画面の向きなどで幅が変わった時に呼ぶ
    var onResize: () -> Void = {}
    private var lastSize = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.16, alpha: 1) : UIColor(red: 0.85, green: 0.86, blue: 0.89, alpha: 1) }
        accessibilityIdentifier = "app-keyboard"
        addSubview(strip)
        addSubview(keys)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = bounds.inset(by: UIEdgeInsets(top: 0, left: safeAreaInsets.left + 4, bottom: 0, right: safeAreaInsets.right + 4))
        strip.frame = CGRect(x: area.minX, y: 0, width: area.width, height: KeyboardView.stripHeight)
        keys.frame = CGRect(x: area.minX, y: KeyboardView.stripHeight, width: area.width, height: KeyboardView.keysHeight)
        guard bounds.size != lastSize else { return }
        lastSize = bounds.size
        onResize()
    }
}

/// 横に並べた候補。押すと、その番号を渡す。
/// UIScrollView で作ると、押した時に UIKit の中（_delayTouchesForEvent:inPhase:）で落ちたので、横に送るのも自分で行う。
final class CandidateStrip: UIView {
    private struct Finger {
        var x: CGFloat
        var time: TimeInterval
        /// 横に送っている。この時は、離しても選ばない。
        var isMoving: Bool
        /// 1 秒に動く長さ
        var speed: CGFloat = 0
    }

    var onChoose: (Int) -> Void = { _ in }
    private var labels: [UILabel] = []
    private var count = 0
    /// すべての候補を並べた長さ。見えている所は bounds.origin.x で決まる。
    private var length: CGFloat = 0
    private var finger: Finger?
    /// 指を離した後に、しばらく流れる動き
    private var flow: UIViewPropertyAnimator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func show(_ items: [String], selected: Int? = nil) {
        while labels.count < items.count { labels.append(makeLabel(labels.count)) }
        let isNew = zip(labels, items).contains { $0.text != $1 } || count != items.count
        count = items.count
        var x: CGFloat = 0
        for (index, label) in labels.enumerated() {
            label.isHidden = index >= items.count
            guard index < items.count else { continue }
            if isNew {
                label.text = items[index]
                label.accessibilityLabel = items[index]
                let width = max(48, label.intrinsicContentSize.width + 30)
                label.frame = CGRect(x: x, y: 4, width: width, height: 40)
            }
            label.backgroundColor = index == selected ? UIColor.tintColor.withAlphaComponent(0.3) : UIColor.clear
            x = label.frame.maxX
        }
        length = x
        stopFlowing()
        if let selected, selected < items.count {
            // 前後の候補も見えるようにする
            let area = labels[selected].frame.insetBy(dx: -60, dy: 0)
            bounds.origin.x = limited(min(max(bounds.minX, area.maxX - bounds.width), area.minX))
        } else if isNew {
            bounds.origin.x = 0
        }
    }

    private func makeLabel(_ index: Int) -> UILabel {
        let label = UILabel()
        label.font = .systemFont(ofSize: 21)
        label.textAlignment = .center
        label.layer.cornerRadius = 8
        label.clipsToBounds = true
        label.isAccessibilityElement = true
        label.accessibilityTraits = .button
        label.accessibilityIdentifier = "candidate-\(index)"
        addSubview(label)
        return label
    }

    // MARK: 指

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        // 流れている途中に触ったら、止めるだけで選ばない
        let wasFlowing = stopFlowing()
        finger = Finger(x: place(of: touch), time: touch.timestamp, isMoving: wasFlowing)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, var finger else { return }
        let x = place(of: touch), moved = x - finger.x
        // 少しのずれは、押したものとする
        guard finger.isMoving || abs(moved) > 10 else { return }
        if finger.isMoving {
            bounds.origin.x = limited(bounds.minX - moved)
            finger.speed = 0.4 * finger.speed + 0.6 * moved / CGFloat(max(touch.timestamp - finger.time, 0.001))
        }
        finger.isMoving = true
        finger.x = x
        finger.time = touch.timestamp
        self.finger = finger
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let finger else { return }
        self.finger = nil
        if finger.isMoving {
            // 止めてから離した時は、流さない
            if touch.timestamp - finger.time < 0.1 { startFlowing(finger.speed) }
            return
        }
        let x = touch.location(in: self).x
        if let index = labels.prefix(count).firstIndex(where: { $0.frame.minX <= x && x < $0.frame.maxX }) { onChoose(index) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finger = nil }

    /// 横に送っても変わらない、画面での位置
    private func place(of touch: UITouch) -> CGFloat { touch.location(in: self).x - bounds.minX }

    /// 両端より先には送らない
    private func limited(_ x: CGFloat) -> CGFloat { min(max(x, 0), max(0, length - bounds.width)) }

    private func startFlowing(_ speed: CGFloat) {
        let end = limited(bounds.minX - speed * 0.3)
        guard abs(end - bounds.minX) > 1 else { return }
        let animator = UIViewPropertyAnimator(duration: 0.8, curve: .easeOut) { [weak self] in self?.bounds.origin.x = end }
        animator.startAnimation()
        flow = animator
    }

    /// 今見えている所で止める。まだ大きく動くところだったら true。
    @discardableResult
    private func stopFlowing() -> Bool {
        guard let flow, flow.isRunning else { return false }
        // 流れている間、bounds はもう終わりの位置になっている
        let rest = abs(bounds.minX - (layer.presentation()?.bounds.minX ?? bounds.minX))
        flow.stopAnimation(true)
        return rest > 10
    }
}
