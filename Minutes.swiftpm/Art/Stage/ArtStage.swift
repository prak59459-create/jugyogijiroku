import CoreGraphics
import CoreText
import Foundation
import QuartzCore

/// 絵に使う色、模様、字
struct ArtSupplies {
    /// 色の名前から、その時のデザインの色
    var color: (String) -> CGColor
    /// 模様の名前と色から、並べて使う 1 枚
    var tile: (_ name: String, _ tint: CGColor) -> CGImage?
    var font: (_ name: String, _ size: Double) -> CTFont
    /// 1 色で塗る時の型紙。塗った形に重ねる色（onSign など）の所は、切り抜く。
    var isStencil = false

    /// 「ink/0.5」のように、名前の後に濃さを書ける
    func paint(_ name: String) -> CGColor {
        guard let slash = name.lastIndex(where: { $0 == Character("/") }) else { return color(name) }
        let alpha = Double(name[name.index(after: slash)...]) ?? 1
        let base: CGColor = color(String(name[..<slash]))
        return base.copy(alpha: base.alpha * alpha) ?? base
    }
}

/// 絵を CALayer に組み立てて動かす。動きは画面を描く側のプログラムが進めるので、アプリが忙しくても止まらず、電池も使わない。
@MainActor
final class ArtStage {
    /// 絵の全体。1 秒ごとの時刻は、この layer が持つ。
    let root = CALayer()
    private let art: Art
    private let supplies: ArtSupplies
    /// 外から来る値と、それで変えるもの
    private var bindings: [String: [(Double) -> Void]] = [:]

    init(_ art: Art, supplies: ArtSupplies) {
        self.art = art
        self.supplies = supplies
        root.bounds = art.bounds
        root.anchorPoint = .zero
        root.position = .zero
        for node in art.nodes { root.addSublayer(build(node)) }
    }

    // MARK: 時刻

    /// 初めから動かす
    func play(from time: Double = 0) {
        root.speed = 1
        root.timeOffset = 0
        root.beginTime = 0
        root.beginTime = root.convertTime(CACurrentMediaTime(), from: nil) - time
    }

    /// その時刻で止める
    func seek(to time: Double) {
        root.speed = 0
        root.beginTime = 0
        root.timeOffset = time
    }

    /// 今の所で止める
    func pause() {
        guard root.speed != 0 else { return }
        seek(to: time)
    }

    /// 動かし始めてからの秒数
    var time: Double { root.convertTime(CACurrentMediaTime(), from: nil) }

    /// 音の大きさなどを渡す。seconds をかけて、なめらかに変わる。
    func set(_ input: String, to ratio: Double, over seconds: Double) {
        guard let changes = bindings[input] else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(seconds)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        for change in changes { change(ratio) }
        CATransaction.commit()
    }

    var inputs: Set<String> { Set(bindings.keys) }

    /// 画面の細かさに合わせて、線をくっきり描く
    func sharpen(_ scale: CGFloat) {
        func walk(_ layer: CALayer) {
            layer.contentsScale = scale
            layer.mask.map(walk)
            layer.sublayers?.forEach(walk)
        }
        walk(root)
    }

    // MARK: 組み立てる

    private func build(_ node: Art.Node) -> CALayer {
        let isTurning = moves(node, "r"), isSizing = moves(node, "s") || moves(node, "sx") || moves(node, "sy")
        let hasTurn = (node.r ?? 0) != 0, hasSize = (node.s ?? 1) != 1 || (node.sx ?? 1) != 1 || (node.sy ?? 1) != 1
        let body = content(node)
        // 回す動きと大きさの動きを 1 つの layer にまとめると、片方がもう片方を消すことがあるので、2 つに分ける
        let isSplit = (isTurning && (isSizing || hasSize)) || (isSizing && hasTurn)
        let outer: CALayer
        if isSplit {
            outer = CALayer()
            place(body, node, turn: 0, movesPosition: false)
            outer.addSublayer(body)
            place(outer, node, turn: node.r ?? 0, scales: false)
        } else {
            outer = body
            place(body, node, turn: node.r ?? 0)
        }
        outer.opacity = Float(node.o ?? 1)
        animate(outer, node)
        animateSize(isSplit ? body : outer, node)
        if let mask = node.mask {
            let layer = CALayer()
            layer.bounds = art.bounds
            layer.anchorPoint = .zero
            layer.position = .zero
            layer.addSublayer(build(mask))
            body.mask = layer
        }
        return outer
    }

    private func moves(_ node: Art.Node, _ key: String) -> Bool { node.a?[key] != nil || node.bind?[key] != nil }

    private func place(_ layer: CALayer, _ node: Art.Node, turn: Double, movesPosition: Bool = true, scales: Bool = true) {
        let pivot = CGPoint(x: node.px ?? 0, y: node.py ?? 0), size = art.bounds.size
        layer.bounds = art.bounds
        layer.anchorPoint = CGPoint(x: pivot.x / size.width, y: pivot.y / size.height)
        layer.position = movesPosition ? CGPoint(x: pivot.x + (node.x ?? 0), y: pivot.y + (node.y ?? 0)) : pivot
        var transform = CATransform3DIdentity
        if turn != 0 { transform = CATransform3DMakeRotation(turn * .pi / 180, 0, 0, 1) }
        if scales {
            let s = node.s ?? 1
            transform = CATransform3DScale(transform, s * (node.sx ?? 1), s * (node.sy ?? 1), 1)
        }
        layer.transform = transform
    }

    /// 形と、中の部品
    private func content(_ node: Art.Node) -> CALayer {
        let shape: CALayer? = node.d.map { draw(node, path: ArtPath.path($0)) } ?? node.t.map { draw(node, path: ArtLetters.path($0, node, font: supplies.font)) }
        guard let children = node.c else {
            let only = shape ?? CALayer()
            return node.clip == nil ? only : clipped(wrap([only]), node)
        }
        return clipped(wrap((shape.map { [$0] } ?? []) + children.map(build)), node)
    }

    private func wrap(_ layers: [CALayer]) -> CALayer {
        let group = CALayer()
        for layer in layers {
            if layer.bounds.isEmpty { fill(layer) }
            group.addSublayer(layer)
        }
        return group
    }

    private func fill(_ layer: CALayer) {
        layer.bounds = art.bounds
        layer.anchorPoint = .zero
        layer.position = .zero
    }

    /// clip の形の外を切り取る。mask と重ならないように、中に入れて返す。
    private func clipped(_ group: CALayer, _ node: Art.Node) -> CALayer {
        guard let clip = node.clip else { return group }
        let edge = CAShapeLayer()
        fill(edge)
        edge.path = ArtPath.path(clip)
        edge.fillRule = node.eo == true ? .evenOdd : .nonZero
        fill(group)
        group.mask = edge
        return wrap([group])
    }

    private func draw(_ node: Art.Node, path: CGPath) -> CALayer {
        let place = reach(node, path), fill = split(node.f, in: place), stroke = split(node.st, in: place)
        if fill.layer == nil, stroke.layer == nil {
            let shape = CAShapeLayer()
            shape.path = path
            shape.fillColor = fill.flat
            shape.strokeColor = stroke.flat
            line(shape, node)
            animateShape(shape, node, fills: node.f != nil, strokes: node.st != nil)
            return shape
        }
        var layers: [CALayer] = []
        if node.f != nil { layers.append(paint(node, path: path, with: fill, strokes: false)) }
        if node.st != nil { layers.append(paint(node, path: path, with: stroke, strokes: true)) }
        return wrap(layers)
    }

    /// 塗りか線の片方だけを、移り変わる色や模様で描く
    private func paint(_ node: Art.Node, path: CGPath, with paint: (flat: CGColor?, layer: CALayer?), strokes: Bool) -> CALayer {
        // 模様を全体に敷くだけなら、切り抜かなくてよい
        if let sheet = paint.layer, !strokes, path.boundingBoxOfPath.contains(art.bounds), path.isRect(nil) { return sheet }
        let shape = CAShapeLayer(), black = CGColor(gray: 0, alpha: 1)
        fill(shape)
        shape.path = path
        shape.fillColor = strokes ? nil : paint.flat ?? black
        shape.strokeColor = strokes ? paint.flat ?? black : nil
        line(shape, node)
        animateShape(shape, node, fills: !strokes && paint.layer == nil, strokes: strokes && paint.layer == nil)
        guard let sheet = paint.layer else { return shape }
        sheet.mask = shape
        return sheet
    }

    private func line(_ shape: CAShapeLayer, _ node: Art.Node) {
        shape.lineWidth = node.w ?? 1
        shape.lineCap = node.cap == "b" ? .butt : node.cap == "s" ? .square : .round
        shape.lineJoin = node.join == "m" ? .miter : node.join == "b" ? .bevel : .round
        shape.fillRule = node.eo == true ? .evenOdd : .nonZero
        shape.strokeStart = node.d0 ?? 0
        shape.strokeEnd = node.d1 ?? 1
        if let dash = node.dash {
            shape.lineDashPattern = dash.map { NSNumber(value: $0) }
            shape.lineDashPhase = node.dp ?? 0
        }
    }

    /// 模様や移り変わる色を敷く範囲。部品は、枠の外に描いてから動かすこともあるので、形のある所まで広げる。
    private func reach(_ node: Art.Node, _ path: CGPath) -> CGRect {
        var box = path.boundingBoxOfPath
        if path.isRect(nil), box.contains(art.bounds) { return art.bounds }
        for shape in node.a?["d"]?.v ?? [] { box = box.union(ArtPath.path(shape.text).boundingBoxOfPath) }
        guard !box.isNull else { return art.bounds }
        let edge = node.st == nil ? 1 : (node.w ?? 1) + 1
        return art.bounds.union(box.insetBy(dx: -edge, dy: -edge))
    }

    private func split(_ paint: Art.Paint?, in place: CGRect) -> (flat: CGColor?, layer: CALayer?) {
        switch paint {
        case nil: return (nil, nil)
        case .color(let name): return (supplies.paint(name), nil)
        case .tile(let name, let tint, let scale): return (nil, sheet(name, tint, scale, in: place))
        case .linear(let line, let stops):
            let gradient = square(stops, from: 0, in: place)
            gradient.startPoint = unit(line[0], line[1], in: place)
            gradient.endPoint = unit(line[2], line[3], in: place)
            return (nil, gradient)
        case .radial(let circle, let stops):
            let gradient = square(stops, from: circle.count > 3 ? circle[3] / circle[2] : 0, in: place)
            gradient.type = .radial
            gradient.startPoint = unit(circle[0], circle[1], in: place)
            gradient.endPoint = unit(circle[0] + circle[2], circle[1] + circle[2], in: place)
            return (nil, gradient)
        }
    }

    /// 模様を敷きつめた layer。大きな 1 枚を作っておいて、要る所だけ見せる。
    private func sheet(_ name: String, _ tint: String, _ scale: Double, in place: CGRect) -> CALayer {
        let layer = CALayer()
        spread(layer, place)
        guard let wall = ArtTile.wall(name, tint, supplies) else { return layer }
        let width = Double(wall.width) * scale, height = Double(wall.height) * scale
        layer.contents = wall
        layer.contentsRect = CGRect(x: 0, y: 0, width: min(place.width / width, 1), height: min(place.height / height, 1))
        return layer
    }

    /// 中の座標を変えずに、layer をその範囲に広げる
    private func spread(_ layer: CALayer, _ place: CGRect) {
        layer.bounds = place
        layer.anchorPoint = .zero
        layer.position = place.origin
    }

    /// 移り変わる色は、縦と横の長さが違うと斜めにゆがむので、正方形にして使う
    private func side(_ place: CGRect) -> Double { max(place.width, place.height) }

    private func unit(_ x: Double, _ y: Double, in place: CGRect) -> CGPoint {
        CGPoint(x: (x - place.minX) / side(place), y: (y - place.minY) / side(place))
    }

    private func square(_ stops: [Art.Paint.Stop], from inner: Double, in place: CGRect) -> CAGradientLayer {
        let gradient = CAGradientLayer()
        spread(gradient, CGRect(origin: place.origin, size: CGSize(width: side(place), height: side(place))))
        gradient.colors = stops.map { supplies.paint($0.color) }
        gradient.locations = stops.map { NSNumber(value: inner + (1 - inner) * $0.at) }
        return gradient
    }

    // MARK: 動き

    private func animate(_ layer: CALayer, _ node: Art.Node) {
        let x = node.px ?? 0, y = node.py ?? 0
        run(layer, node, "x", "position.x") { $0 + x }
        run(layer, node, "y", "position.y") { $0 + y }
        run(layer, node, "r", "transform.rotation.z") { $0 * .pi / 180 }
        run(layer, node, "o", "opacity") { $0 }
    }

    private func animateSize(_ layer: CALayer, _ node: Art.Node) {
        run(layer, node, "s", "transform.scale") { $0 }
        run(layer, node, "sx", "transform.scale.x") { $0 }
        run(layer, node, "sy", "transform.scale.y") { $0 }
    }

    private func animateShape(_ shape: CAShapeLayer, _ node: Art.Node, fills: Bool, strokes: Bool) {
        run(shape, node, "d0", "strokeStart") { $0 }
        run(shape, node, "d1", "strokeEnd") { $0 }
        run(shape, node, "w", "lineWidth") { $0 }
        run(shape, node, "dp", "lineDashPhase") { $0 }
        if let motion = node.a?["d"] { shape.add(animation(motion, "path") { ArtPath.path($0.text) }, forKey: "d") }
        if fills, let motion = node.a?["f"] { shape.add(animation(motion, "fillColor") { supplies.paint($0.text) }, forKey: "f") }
        if strokes, let motion = node.a?["st"] { shape.add(animation(motion, "strokeColor") { supplies.paint($0.text) }, forKey: "st") }
    }

    /// 数の動きと、外からの値
    private func run(_ layer: CALayer, _ node: Art.Node, _ key: String, _ path: String, _ convert: @escaping (Double) -> Double) {
        if let motion = node.a?[key] {
            layer.add(animation(motion, path) { NSNumber(value: convert($0.number)) }, forKey: key)
        } else if let binding = node.bind?[key] {
            let change: (Double) -> Void = { ratio in layer.setValue(convert(binding.value(ratio)), forKeyPath: path) }
            change(0)
            bindings[binding.input, default: []].append(change)
        }
    }

    private func animation(_ motion: Art.Motion, _ path: String, _ convert: (Art.Value) -> Any) -> CAKeyframeAnimation {
        let count = motion.v.count
        let times: [Double] = motion.t ?? (0..<count).map { Double($0) / Double(max(count - 1, 1)) }
        var values: [Any] = [], keys: [Double] = [], curves: [Art.Curve] = []
        func add(_ value: Any, at time: Double, _ curve: Art.Curve) {
            if !values.isEmpty { curves.append(curve) }
            values.append(value)
            keys.append(time)
        }
        for index in 0..<count {
            let value = convert(motion.v[index]), curve: Art.Curve = index == 0 ? .linear : motion.e?.curve(index - 1) ?? .linear
            if index == 0, times[0] > 0 { add(value, at: 0, .linear) }
            if curve.points.isEmpty, let last = values.last {
                add(last, at: times[index], .linear)
                add(value, at: times[index], .linear)
            } else {
                add(value, at: times[index], curve)
            }
        }
        if let last = values.last, let end = keys.last, end < 1 { add(last, at: 1, .linear) }
        let animation = CAKeyframeAnimation(keyPath: path)
        animation.values = values
        animation.keyTimes = keys.map { NSNumber(value: $0) }
        animation.timingFunctions = curves.map { curve in
            let p = curve.points.map(Float.init)
            return p.count == 4 ? CAMediaTimingFunction(controlPoints: p[0], p[1], p[2], p[3]) : CAMediaTimingFunction(name: .linear)
        }
        // 0 は「今すぐ」の意味になるので、ほんの少しずらす
        animation.beginTime = max(motion.b ?? 0, 0.0001)
        animation.duration = motion.d
        animation.repeatCount = motion.n == 0 ? Float.infinity : Float(motion.n ?? 1)
        animation.autoreverses = motion.alt == true
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        return animation
    }
}
