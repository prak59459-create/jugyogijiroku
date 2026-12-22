import Foundation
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
final class CandidateStrip: UIScrollView {
    var onChoose: (Int) -> Void = { _ in }
    private var labels: [UILabel] = []
    private var count = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsHorizontalScrollIndicator = false
        alwaysBounceHorizontal = true
        contentInsetAdjustmentBehavior = .never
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
        contentSize = CGSize(width: x, height: 1)
        if let selected, selected < items.count {
            scrollRectToVisible(labels[selected].frame.insetBy(dx: -60, dy: 0), animated: false)
        } else if isNew {
            contentOffset = .zero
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

    /// 横に送った時は touchesCancelled になるので、選ばれない
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        guard !isDragging, let x = touches.first?.location(in: self).x else { return }
        if let index = labels.prefix(count).firstIndex(where: { $0.frame.minX <= x && x < $0.frame.maxX }) { onChoose(index) }
    }
}
