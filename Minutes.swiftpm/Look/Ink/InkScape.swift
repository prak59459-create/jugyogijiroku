import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 流れていく山なみ 1 つ分の決まり。奥の山ほど、大きく、うすく、ゆっくり動く。
struct ScapeBand: Sendable {
    /// 山と山の間（pt）
    var gap: Double
    /// 1 秒に流れる長さ（pt）
    var speed: Double
    /// いちばん高い山の、絵の高さに対する割合
    var high: Double
    /// 山はだの傾き
    var steep: Double
    var fill: String
    var fillAlpha: Double
    var edge: String
    var edgeAlpha: Double
    /// 峰の線の太さ
    var line: Double
    var seed: Int

    static let far = ScapeBand(gap: 84, speed: 8, high: 0.58, steep: 0.5, fill: "usu", fillAlpha: 0.4, edge: "usu", edgeAlpha: 0.8, line: 2.6, seed: 41)
    static let middle = ScapeBand(gap: 48, speed: 15, high: 0.42, steep: 0.46, fill: "usu", fillAlpha: 0.74, edge: "sumi", edgeAlpha: 0.55, line: 3.4, seed: 23)
    static let near = ScapeBand(gap: 24, speed: 25, high: 0.25, steep: 0.42, fill: "sumi", fillAlpha: 0.7, edge: "sumi", edgeAlpha: 1, line: 3.8, seed: 7)
}

/// 山なみの形
struct Ridge {
    var band: ScapeBand
    /// 山 1 つずつの高さ（0 から 1）。番号は、右から左へ増える。
    var peaks: (Int) -> Double
    /// 水面の高さと、いちばん高い山の高さ（pt）
    var sea: Double
    var tall: Double
    private let rough: Wobble
    private let fine: Wobble
    private let thick: Wobble

    init(band: ScapeBand, sea: Double, tall: Double, peaks: @escaping (Int) -> Double) {
        self.band = band
        self.peaks = peaks
        self.sea = sea
        self.tall = tall
        rough = Wobble(band.seed, every: 1.3)
        fine = Wobble(band.seed + 5, every: 0.4)
        thick = Wobble(band.seed + 9, every: 3.1)
    }

    /// その場所の高さ（0 から 1）。まわりの山のうち、いちばん高く見えるもの。
    private func height(_ place: Double) -> Double {
        let near = Int(place.rounded(.down))
        var best = 0.0
        for index in (near - 3)...(near + 4) {
            let peak = peaks(index)
            guard peak > 0 else { continue }
            let away = abs(place - Double(index)) * band.steep / peak
            if away < 1 { best = max(best, peak * (1 - pow(away, 0.84))) }
        }
        return best
    }

    /// 山と、峰の線。first から last までの山の間。x は、first の山を 0 として、左へ進むほど小さい。
    func shapes(from first: Int, to last: Int, step: Double = 4) -> (body: Path, edge: Path) {
        let width = Double(last - first) * band.gap, count = max(Int(width / step), 2)
        var top: [CGPoint] = [], under: [CGPoint] = []
        for index in 0...count {
            let along = width * Double(index) / Double(count), place = Double(first) + along / band.gap, high = height(place), x = Double(first) * band.gap + along
            let shake = (rough.at(x / 7) * 2 + fine.at(x / 7)) * min(high * 6, 1), y = sea - high * tall - shake
            top.append(CGPoint(x: -along, y: y))
            let wide = band.line * max(0.2, 0.6 + 0.5 * thick.at(x / 9)) * min(high * 9, 1)
            under.append(CGPoint(x: -along, y: y + wide))
        }
        var body = Path(), edge = Path()
        body.move(to: CGPoint(x: 0, y: sea))
        body.addLines([CGPoint(x: 0, y: sea)] + top + [CGPoint(x: -width, y: sea)])
        body.closeSubpath()
        edge.addLines(top + under.reversed())
        edge.closeSubpath()
        return (body, edge)
    }
}

/// 声で描く山水。かえるの舟が左へ進み、通った後に、声の大きさの山が残っていく。
struct InkScape: View {
    var level: Double
    var isRunning: Bool
    @Environment(\.lookCourse) private var course
    /// さわった所で、鯉がはねる
    @State private var leaps = 0
    @State private var leapPlace = CGPoint.zero

    /// 水面の高さと、舟の場所の割合
    static let sea = 0.8, front = 0.25

    var body: some View {
        GeometryReader { place in
            let size = place.size, sea = size.height * InkScape.sea, front = size.width * InkScape.front
            ZStack(alignment: .topLeading) {
                ScapePaper()
                ScapeSun(progress: course.progress)
                view
                Group { if isRunning { ArtView("boat") } else { ArtImage("boat") } }
                    .frame(width: 128, height: 110.8)
                    .offset(y: -5 * min(max(level, 0), 1))
                    .animation(.easeOut(duration: 0.18), value: level)
                    .position(x: front - 40, y: sea - 33)
                if leaps > 0 { ArtView("leap", turn: leaps).frame(width: 150, height: 120).position(x: leapPlace.x, y: min(max(leapPlace.y - 30, sea - 30), size.height - 48)) }
            }
            .contentShape(.rect)
            .onTapGesture { spot in
                leapPlace = spot
                if Look.shared.moves { leaps += 1 }
            }
        }
        .clipped()
    }

    @ViewBuilder private var view: some View {
        #if canImport(UIKit)
        if Look.shared.moves { LiveScape(level: level, isRunning: isRunning, points: course.points, palette: Look.shared.palette) } else { ScapePicture() }
        #else
        ScapePicture()
        #endif
    }
}

/// 山水を描く紙
private struct ScapePaper: View {
    var body: some View {
        Paper.card
            .overlay { if let grain = Grain.paint("washi", "cha") { Rectangle().fill(grain).opacity(Look.shared.isNight ? 0.1 : 0.32) } }
            .overlay(alignment: .bottom) {
                GeometryReader { place in
                    LinearGradient(colors: [Paper.named("awa").opacity(0.75), Paper.named("awa").opacity(0.12)], startPoint: .top, endPoint: .bottom)
                        .frame(height: place.size.height * (1 - InkScape.sea)).frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
    }
}

/// 授業の始まりに右からのぼり、終わりに左へしずむ日。夜は、金の月。
private struct ScapeSun: View {
    var progress: Double?

    var body: some View {
        GeometryReader { place in
            let ratio = min(max(progress ?? 0.5, 0), 1), size = min(place.size.height * 0.19, 74), isNight = Look.shared.isNight
            InkBlot(seed: 6, rag: 0.012).fill(Paper.named(isNight ? "kinLight" : "shu")).frame(width: size, height: size)
                .background { if isNight { Circle().fill(RadialGradient(colors: [Paper.named("kinLight").opacity(0.4), Paper.named("kinLight").opacity(0)], center: .center, startRadius: size * 0.4, endRadius: size)).padding(-size * 0.5) } }
                .position(x: place.size.width * (0.88 - 0.74 * ratio), y: place.size.height * (0.55 - 0.13 * sin(ratio * .pi)))
        }
    }
}

/// 動かさない時の山水
private struct ScapePicture: View {
    var body: some View {
        Canvas { context, size in
            let palette = Look.shared.palette, sea = Double(size.height) * InkScape.sea, front = Double(size.width) * InkScape.front, card = Color(cgColor: palette.cg("card"))
            func color(_ name: String, _ alpha: Double) -> GraphicsContext.Shading { .color(Color(cgColor: palette.cg(name)).opacity(alpha)) }
            let bands: [ScapeBand] = [.far, .middle, .near]
            for band in bands {
                let count = Int((Double(size.width) - front) / band.gap) + 5
                let ridge = Ridge(band: band, sea: sea, tall: Double(size.height) * band.high) { index in index < 0 ? 0 : ScapePicture.peak(index, band.seed) }
                let shapes = ridge.shapes(from: 0, to: count)
                var part = context
                // 初めの山を舟の所に置き、左右を裏返す
                part.translateBy(x: front + 6, y: 0)
                part.scaleBy(x: -1, y: 1)
                part.fill(shapes.body, with: color(band.fill, band.fillAlpha))
                part.fill(shapes.edge, with: color(band.edge, band.edgeAlpha))
                let top = sea - Double(size.height) * band.high * 0.75
                context.fill(
                    Path(CGRect(x: 0, y: top, width: Double(size.width), height: sea - top)),
                    with: .linearGradient(Gradient(colors: [card.opacity(0), card.opacity(0.86)]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: sea)))
            }
        }
    }

    private static func peak(_ index: Int, _ seed: Int) -> Double {
        let wave = abs(sin(Double(index) * 1.7 + Double(seed)) * sin(Double(index) * 0.63 + 1))
        return 0.3 + 0.7 * wave
    }
}

#if canImport(UIKit)
private struct LiveScape: UIViewRepresentable {
    var level: Double
    var isRunning: Bool
    var points: [LessonPoint]
    var palette: Palette

    func makeUIView(context: Context) -> ScapeHost { ScapeHost() }

    func updateUIView(_ host: ScapeHost, context: Context) {
        host.wear(palette)
        host.peak = max(host.peak, level)
        host.mark(points)
        host.isRunning = isRunning
    }
}

/// 山なみは、初めに 1 度だけ動かし始めて、後は画面を描く側に任せる。声が届くたびに、新しい山と葦だけを足す。
final class ScapeHost: UIView {
    /// 前に見てから、いちばん大きかった声
    var peak: Double = 0
    var isRunning = false { didSet { if isRunning != oldValue { run() } } }

    private var palette: Palette?
    private var ranges: [ScapeRange] = []
    /// 山なみを入れる所。舟より左は、まだ何も描いていない紙にする。
    private let scene = CALayer()
    private let fade = CAGradientLayer()
    /// 近い山を、水にうつす
    private let mirror = CAReplicatorLayer()
    private let water = CAGradientLayer()
    private let ripples = [CAShapeLayer(), CAShapeLayer()]
    private var mists: [CAGradientLayer] = []
    private var reeds: [CALayer] = []
    private var running: Task<Void, Never>?
    /// 流れ始めた時刻と、それまでに流れた秒数
    private var began: CFTimeInterval?
    private var passed = 0.0
    /// 立てた旗
    private var marks: Set<Int>?
    private var built = CGSize.zero
    private static let tick = 0.11

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        clipsToBounds = true
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)]
        scene.mask = fade
        mirror.instanceCount = 2
        mirror.instanceTransform = CATransform3DMakeScale(1, -0.45, 1)
        mirror.instanceAlphaOffset = -0.72
        layer.addSublayer(scene)
        layer.addSublayer(water)
        for ripple in ripples { layer.addSublayer(ripple) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func wear(_ palette: Palette) {
        guard palette.isNight != self.palette?.isNight else { return }
        self.palette = palette
        built = .zero
        setNeedsLayout()
    }

    private var sea: Double { Double(bounds.height) * InkScape.sea }
    private var front: Double { Double(bounds.width) * InkScape.front }

    /// 流れ始めてからの秒数
    private var seconds: Double { passed + (began.map { CACurrentMediaTime() - $0 } ?? 0) }

    // MARK: 組み立てる

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let palette, bounds.width > 60, bounds.height > 60, bounds.size != built else { return }
        built = bounds.size
        let isMoving = began != nil
        if isMoving { stop() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        build(palette)
        CATransaction.commit()
        if isMoving { start() }
    }

    private func build(_ palette: Palette) {
        for part in scene.sublayers ?? [] { part.removeFromSuperlayer() }
        for part in mirror.sublayers ?? [] { part.removeFromSuperlayer() }
        reeds = []
        mists = []
        scene.frame = bounds
        fade.frame = bounds
        let edge = Double(bounds.width)
        fade.locations = [NSNumber(value: (front - 46) / edge), NSNumber(value: (front + 44) / edge)]

        let old = ranges
        let bands: [ScapeBand] = [.far, .middle, .near]
        ranges = bands.enumerated().map { item -> ScapeRange in
            let range = ScapeRange(item.element, palette: palette, size: bounds.size, sea: sea, front: front, seconds: seconds)
            if item.offset < old.count { range.take(from: old[item.offset]) } else { range.begin() }
            return range
        }
        let card = palette.cg("card")
        for (index, range) in ranges.enumerated() {
            if index == 2 {
                // うつす線が、水面に来るようにする
                mirror.frame = CGRect(x: 0, y: sea - Double(bounds.height), width: Double(bounds.width), height: Double(bounds.height) * 2)
                range.layer.position.y = Double(bounds.height) - sea
                mirror.addSublayer(range.layer)
                scene.addSublayer(mirror)
            } else {
                scene.addSublayer(range.layer)
                let mist = CAGradientLayer(), top = sea - Double(bounds.height) * range.band.high * 0.75
                mist.colors = [card.copy(alpha: 0) ?? card, card.copy(alpha: 0.88) ?? card]
                mist.frame = CGRect(x: 0, y: top, width: Double(bounds.width), height: sea - top + 1)
                mists.append(mist)
                scene.addSublayer(mist)
            }
            range.draw()
        }
        dressWater(palette)
    }

    /// 水面。うつった山が、少しすける。
    private func dressWater(_ palette: Palette) {
        let deep = palette.cg("awa"), card = palette.cg("card"), high = Double(bounds.height) - sea
        water.frame = CGRect(x: 0, y: sea, width: Double(bounds.width), height: high)
        water.colors = [deep.copy(alpha: 0.35) ?? deep, card.copy(alpha: 0.9) ?? card]
        for (index, ripple) in ripples.enumerated() {
            var path = Path(), dice = Dice(index * 5 + 3)
            for number in 0..<15 {
                let x = dice.roll() * Double(bounds.width), y = sea + 8 + dice.roll() * (high - 12), long = 24 + dice.roll() * 56
                path.addPath(Fude.line(CGPoint(x: x, y: y), CGPoint(x: x + long, y: y), width: 2, ScapeHost.press, bow: 1.4, seed: number, gap: 7))
            }
            ripple.path = path.cgPath
            ripple.fillColor = palette.cg("usu").copy(alpha: 0.7)
            guard ripple.animation(forKey: "drift") == nil else { continue }
            let drift = CABasicAnimation(keyPath: "transform.translation.x")
            drift.fromValue = index == 0 ? -7 : 8
            drift.toValue = index == 0 ? 7 : -8
            drift.duration = index == 0 ? 3.4 : 4.6
            drift.autoreverses = true
            drift.repeatCount = .infinity
            drift.isRemovedOnCompletion = false
            drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            ripple.add(drift, forKey: "drift")
        }
    }

    private static let press: [Press] = [Press(0, 0.2), Press(0.4, 1), Press(1, 0.2)]

    // MARK: 動かす

    override func didMoveToWindow() {
        super.didMoveToWindow()
        run()
    }

    private func run() {
        running?.cancel()
        running = nil
        guard isRunning, window != nil else { return stop() }
        start()
        running = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(ScapeHost.tick))
                self?.advance()
            }
        }
    }

    private func start() {
        guard began == nil else { return }
        for range in ranges { range.flow(from: passed) }
        began = CACurrentMediaTime()
    }

    private func stop() {
        guard began != nil else { return }
        passed = seconds
        began = nil
        for range in ranges { range.freeze(at: passed) }
    }

    private func advance() {
        guard began != nil, !ranges.isEmpty else { return }
        let voice = min(max(peak, 0), 1), now = seconds
        peak = 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for range in ranges { range.hear(voice, at: now) }
        grow(voice, at: now)
        CATransaction.commit()
        // 動きの終わりが来る前に、始め直す
        if let began, CACurrentMediaTime() - began > ScapeRange.lap - 60 {
            stop()
            start()
        }
    }

    /// 水ぎわに、今の声の高さの葦を 1 本生やす
    private func grow(_ voice: Double, at now: Double) {
        guard let palette, let range = ranges.last else { return }
        let number = reeds.count % 3 + 1, reed = CALayer(), tall = 5 + voice * Double(bounds.height) * 0.17 * Double.random(in: 0.8...1), wide = 3 + tall * 0.055
        reed.contents = ArtShelf.image("reed." + String(number), palette, scale: 3)
        reed.anchorPoint = CGPoint(x: 0.5, y: 1)
        reed.bounds = CGRect(x: 0, y: 0, width: wide, height: tall)
        reed.position = CGPoint(x: -range.travel(now) + 4, y: sea + 1)
        range.layer.addSublayer(reed)
        reeds.append(reed)
        let spring = CASpringAnimation(keyPath: "transform.scale.y")
        spring.fromValue = 0.05
        spring.toValue = 1
        spring.damping = 9
        spring.stiffness = 190
        spring.duration = 0.8
        reed.add(spring, forKey: "grow")
        let edge = Double(bounds.width) - front + 20
        while let first = reeds.first, Double(first.position.x) + range.travel(now) > edge {
            first.removeFromSuperlayer()
            reeds.removeFirst()
        }
    }

    // MARK: 印

    /// 印を付けたら、舟の所に旗を立てる。旗は、山といっしょに流れていく。
    func mark(_ points: [LessonPoint]) {
        let known = marks, all = Set(points.map(\.id))
        marks = all
        guard let known, let palette, let range = ranges.last else { return }
        for point in points where !known.contains(point.id) {
            let flag = CALayer(), pole = CALayer(), seal = CAShapeLayer(), letter = CALayer()
            flag.bounds = CGRect(x: 0, y: 0, width: 34, height: 78)
            flag.anchorPoint = CGPoint(x: 0.5, y: 1)
            flag.position = CGPoint(x: -range.travel(seconds) + 34, y: sea + 3)
            pole.frame = CGRect(x: 15.8, y: 30, width: 2.4, height: 48)
            pole.backgroundColor = palette.cg("sumi")
            seal.path = SealShape(seed: 5, chips: 4).path(in: CGRect(x: 0, y: 0, width: 34, height: 34)).cgPath
            seal.fillColor = palette.cg(point.name)
            letter.contents = ArtShelf.image("mark." + point.name, palette, scale: 3)
            letter.frame = CGRect(x: 3, y: 3, width: 28, height: 28)
            for part in [pole, seal, letter] { flag.addSublayer(part) }
            range.layer.addSublayer(flag)
            let drop = CASpringAnimation(keyPath: "transform.scale")
            drop.fromValue = 0.1
            drop.toValue = 1
            drop.damping = 10
            drop.stiffness = 170
            drop.duration = 0.9
            flag.add(drop, forKey: "drop")
        }
    }

    deinit { running?.cancel() }
}

/// 流れていく山なみ 1 つ
@MainActor
private final class ScapeRange {
    let band: ScapeBand
    let layer = CALayer()
    private let palette: Palette
    private let size: CGSize
    private let sea: Double
    private let front: Double
    private let start: Double
    private var peaks: [Double] = []
    /// 次の山までに聞こえた、いちばん大きい声と、その平均
    private var loud = 0.0
    private var sum = 0.0
    private var heard = 0
    private var pieces: [Int: (body: CAShapeLayer, edge: CAShapeLayer)] = [:]
    /// 1 枚の layer に描く、山の数
    private static let count = 8
    /// 1 回の動きの長さ（秒）
    static let lap = 3600.0

    init(_ band: ScapeBand, palette: Palette, size: CGSize, sea: Double, front: Double, seconds: Double) {
        self.band = band
        self.palette = palette
        self.size = size
        self.sea = sea
        self.front = front
        start = seconds
        layer.anchorPoint = .zero
        layer.position = CGPoint(x: front, y: 0)
    }

    /// 流れ始めてから seconds 秒たった時に、初めの山がある所。舟からの長さ。
    func travel(_ seconds: Double) -> Double { lead + seconds * band.speed }

    /// 初めから右はしまで描いてある分
    private var lead: Double { (Double(ScapeRange.longest) / band.gap).rounded(.up) * band.gap }
    private static let longest = 1100

    /// 初めは、低い山だけを並べておく
    func begin() {
        var dice = Dice(band.seed)
        while Double(peaks.count) * band.gap <= travel(start) { peaks.append(0.16 + 0.3 * dice.roll() * dice.roll()) }
    }

    /// 大きさや色が変わった時は、山の高さを引きつぐ
    func take(from old: ScapeRange) {
        peaks = old.peaks
        (loud, sum, heard) = (old.loud, old.sum, old.heard)
    }

    func draw() {
        layer.position.x = front + travel(start)
        let last = peaks.count / ScapeRange.count, first = max(0, Int((travel(start) - Double(size.width)) / band.gap) / ScapeRange.count)
        for number in first...max(last, first) { draw(number, grows: false) }
    }

    // MARK: 声

    func hear(_ voice: Double, at seconds: Double) {
        loud = max(loud, voice)
        sum += voice
        heard += 1
        guard Double(peaks.count) * band.gap <= travel(seconds) else { return }
        let height = 0.1 + 0.9 * min(1, loud * 0.62 + sum / Double(max(heard, 1)) * 0.6) * Double.random(in: 0.72...1)
        while Double(peaks.count) * band.gap <= travel(seconds) { peaks.append(height) }
        (loud, sum, heard) = (0, 0, 0)
        let newest = peaks.count - 1
        for number in Set([max(newest - 4, 0) / ScapeRange.count, newest / ScapeRange.count, (newest + 3) / ScapeRange.count]) { draw(number, grows: true) }
        // 右へ出ていった山は外す
        for (number, piece) in pieces where travel(seconds) - Double((number + 1) * ScapeRange.count) * band.gap + front > Double(size.width) + 20 {
            piece.body.removeFromSuperlayer()
            piece.edge.removeFromSuperlayer()
            pieces[number] = nil
        }
    }

    /// number 番目の 1 枚を描く。grows なら、今の形から、ゆっくりもり上がる。
    private func draw(_ number: Int, grows: Bool) {
        let first = number * ScapeRange.count, peaks = self.peaks
        let ridge = Ridge(band: band, sea: sea, tall: Double(size.height) * band.high) { index in peaks.indices.contains(index) ? peaks[index] : 0 }
        let shapes = ridge.shapes(from: first, to: first + ScapeRange.count)
        let piece = pieces[number] ?? make(first)
        pieces[number] = piece
        for (part, path) in [(piece.body, shapes.body.cgPath), (piece.edge, shapes.edge.cgPath)] {
            if grows, let old = part.presentation()?.path ?? part.path {
                let grow = CABasicAnimation(keyPath: "path")
                grow.fromValue = old
                grow.toValue = path
                grow.duration = 1.1
                grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
                part.add(grow, forKey: "grow")
            }
            part.path = path
        }
    }

    private func make(_ first: Int) -> (body: CAShapeLayer, edge: CAShapeLayer) {
        let body = CAShapeLayer(), edge = CAShapeLayer()
        body.fillColor = palette.cg(band.fill).copy(alpha: band.fillAlpha)
        edge.fillColor = palette.cg(band.edge).copy(alpha: band.edgeAlpha)
        for part in [body, edge] {
            part.position = CGPoint(x: -Double(first) * band.gap, y: 0)
            layer.addSublayer(part)
        }
        return (body, edge)
    }

    // MARK: 流れ

    func flow(from seconds: Double) {
        let from = front + travel(seconds), move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = from
        move.toValue = from + band.speed * ScapeRange.lap
        move.duration = ScapeRange.lap
        move.isRemovedOnCompletion = false
        move.fillMode = .forwards
        layer.add(move, forKey: "flow")
    }

    func freeze(at seconds: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.position.x = front + travel(seconds)
        layer.removeAnimation(forKey: "flow")
        CATransaction.commit()
    }
}
#endif
