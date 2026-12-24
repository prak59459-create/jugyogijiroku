import UIKit

/// 指か Apple Pencil で字を書く所。書くのを止めると読み取り、候補にする。
final class HandwritingPad: UIView {
    /// 読めた字の候補。書き直すたびに呼ぶ。
    var onRead: ([String]) -> Void = { _ in }

    private var strokes: [[CGPoint]] = []
    private var current: (touch: UITouch, points: [CGPoint])?
    /// ペンで書いた後は、手が触れても線を引かない
    private var usesPencil = false
    private let ink = CAShapeLayer()
    private let guide = CAShapeLayer()
    private let hint = UILabel()
    private var reading: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.24, alpha: 1) : .white }
        layer.cornerRadius = 10
        clipsToBounds = true
        isMultipleTouchEnabled = true
        guide.fillColor = nil
        guide.lineWidth = 1
        guide.lineDashPattern = [4, 4]
        ink.fillColor = nil
        ink.lineWidth = 5
        ink.lineCap = .round
        ink.lineJoin = .round
        layer.addSublayer(guide)
        layer.addSublayer(ink)
        hint.text = "ここに指かペンで書くと、上に候補が出ます。読めない漢字も入れられます。"
        hint.textColor = .secondaryLabel
        hint.font = .preferredFont(forTextStyle: .subheadline)
        hint.adjustsFontForContentSizeCategory = true
        hint.textAlignment = .center
        hint.numberOfLines = 0
        hint.isAccessibilityElement = false
        addSubview(hint)
        // 読み上げを使っていても、そのまま指で書けるようにする
        isAccessibilityElement = true
        accessibilityTraits = .allowsDirectInteraction
        accessibilityLabel = "手書きの欄"
        accessibilityIdentifier = "handwriting-pad"
        colorLines()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (pad: HandwritingPad, _: UITraitCollection) in pad.colorLines() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    override func layoutSubviews() {
        super.layoutSubviews()
        hint.frame = bounds.insetBy(dx: 24, dy: 0)
        // 1 文字の幅の目安になる、縦の線
        let path = UIBezierPath()
        var x = bounds.height
        while bounds.height > 0, x < bounds.width - 20 {
            path.move(to: CGPoint(x: x, y: 8))
            path.addLine(to: CGPoint(x: x, y: bounds.maxY - 8))
            x += bounds.height
        }
        guide.path = path.cgPath
    }

    private func colorLines() {
        ink.strokeColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
        guide.strokeColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }

    func clear() {
        strokes = []
        current = nil
        changed()
    }

    /// 最後の 1 画を消す
    func undoStroke() {
        if !strokes.isEmpty { strokes.removeLast() }
        changed()
    }

    // MARK: 書く

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first(where: { $0.type == .pencil }) ?? touches.first else { return }
        if touch.type == .pencil {
            // 手が先に触れて引いた線は、なかったことにする
            if current?.touch.type != .pencil { current = nil }
            usesPencil = true
        } else if usesPencil {
            return
        }
        guard current == nil else { return }
        current = (touch, [touch.location(in: self)])
        hint.isHidden = true
        reading?.cancel()
        draw()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard var stroke = current, touches.contains(stroke.touch) else { return }
        for touch in event?.coalescedTouches(for: stroke.touch) ?? [stroke.touch] {
            let point = touch.location(in: self)
            if bounds.contains(point) { stroke.points.append(point) }
        }
        current = stroke
        draw()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches) }

    private func finish(_ touches: Set<UITouch>) {
        guard let stroke = current, touches.contains(stroke.touch) else { return }
        current = nil
        strokes.append(stroke.points)
        changed()
    }

    private func draw() {
        let writing: [[CGPoint]] = current.map { [$0.points] } ?? []
        ink.path = HandwritingPad.path(strokes + writing).cgPath
    }

    private static func path(_ strokes: [[CGPoint]]) -> UIBezierPath {
        let path = UIBezierPath()
        for points in strokes {
            guard let first = points.first else { continue }
            path.move(to: first)
            // 点だけの時も、丸い点になるように少しだけ動かす
            if points.count == 1 { path.addLine(to: CGPoint(x: first.x + 0.5, y: first.y)) }
            for point in points.dropFirst() { path.addLine(to: point) }
        }
        return path
    }

    // MARK: 読む

    private func changed() {
        draw()
        hint.isHidden = !strokes.isEmpty
        accessibilityValue = strokes.isEmpty ? "空" : "\(strokes.count)画"
        reading?.cancel()
        guard !strokes.isEmpty else { return onRead([]) }
        reading = Task { [weak self] in
            // 次の 1 画を書くのを待つ
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let (image, isShort) = self?.picture() else { return }
            let found = await Task.detached(priority: .userInitiated) { HandwritingReader.candidates(in: image, isShort: isShort) }.value
            guard !Task.isCancelled else { return }
            self?.onRead(found)
        }
    }

    /// 書いた所だけを、白い紙に黒で写す。1、2 文字だけなら isShort。
    private func picture() -> (image: CGImage, isShort: Bool)? {
        let path = HandwritingPad.path(strokes)
        var area = path.bounds.insetBy(dx: -14, dy: -14)
        guard area.width > 0, area.height > 0 else { return nil }
        let isShort = area.width < bounds.height * 1.2
        if isShort {
            // 「一」や「し」のように細長い字も、四角い紙の真ん中に置く
            let side = max(area.width, area.height)
            area = area.insetBy(dx: (area.width - side) / 2, dy: (area.height - side) / 2)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let picture = UIGraphicsImageRenderer(size: area.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: area.size))
            context.cgContext.translateBy(x: -area.minX, y: -area.minY)
            UIColor.black.setStroke()
            path.lineWidth = 6
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
        return picture.cgImage.map { ($0, isShort) }
    }

    /// 面を開き直した時に、指でも書けるようにする
    func reset() {
        usesPencil = false
        clear()
    }
}
