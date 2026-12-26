import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 声の大きさを、太陽のまわりの光のすじで見せる。ほうき星が 1 周する間に、すじを 1 本ずつ書きかえていく。
public struct Corona: View {
    var level: Double
    var isRunning: Bool

    public init(level: Double, isRunning: Bool) {
        self.level = level
        self.isRunning = isRunning
    }

    public var body: some View {
        #if canImport(UIKit)
        if Look.shared.moves { LiveCorona(level: level, isRunning: isRunning, palette: Look.shared.palette) } else { CoronaPicture() }
        #else
        CoronaPicture()
        #endif
    }

    /// すじの数
    static let count = 120
    /// 囲みの半分を 1 とした、すじの始まりと、いちばん長い時の長さ
    static let inner: CGFloat = 0.52, longest: CGFloat = 0.38
    static let shortest: CGFloat = 0.012

    static func length(_ level: Double) -> CGFloat { shortest + longest * CGFloat(min(max(level, 0), 1)) }
}

/// 動かさない時の形
private struct CoronaPicture: View {
    var body: some View {
        let light: Color = Paper.named("sunLight"), gold: Color = Paper.named("sun")
        Canvas { context, size in
            let half = min(size.width, size.height) / 2, center = CGPoint(x: size.width / 2, y: size.height / 2), head = 72
            for index in 0..<Corona.count {
                let wave = abs(sin(Double(index) * 0.31) * sin(Double(index) * 0.083 + 1) * (0.6 + 0.4 * sin(Double(index) * 1.7)))
                let old = Double((head - index + Corona.count) % Corona.count) / Double(Corona.count), angle = Double(index) * 2 * .pi / Double(Corona.count) - .pi / 2
                let near = half * Corona.inner, far = near + half * Corona.length(wave * 0.9)
                var ray = Path()
                ray.move(to: CGPoint(x: center.x + near * cos(angle), y: center.y + near * sin(angle)))
                ray.addLine(to: CGPoint(x: center.x + far * cos(angle), y: center.y + far * sin(angle)))
                context.stroke(ray, with: .color((old < 0.3 ? light : gold).opacity(1 - old * 0.86)), style: StrokeStyle(lineWidth: half * 0.016, lineCap: .round))
            }
        }
    }
}

#if canImport(UIKit)
private struct LiveCorona: UIViewRepresentable {
    var level: Double
    var isRunning: Bool
    var palette: Palette

    func makeUIView(context: Context) -> CoronaHost { CoronaHost() }

    func updateUIView(_ host: CoronaHost, context: Context) {
        host.wear(palette)
        host.peak = max(host.peak, level)
        host.isRunning = isRunning
    }
}

/// 0.1 秒ごとに、すじを 1 本だけ動かす。残りの動きは Core Animation に任せるので、電池をほとんど使わない。
final class CoronaHost: UIView {
    /// 前にすじを書いてから、いちばん大きかった声
    var peak: Double = 0
    var isRunning = false { didSet { if isRunning != oldValue { run() } } }

    private var rays: [CALayer] = []
    private var lengths = [CGFloat](repeating: Corona.shortest, count: Corona.count)
    private let comet = CALayer()
    private var palette: Palette?
    private var running: Task<Void, Never>?
    /// 次に書くすじ
    private var upcoming = 0
    private static let tick = 0.1
    /// 書いてから消えるまでの時間
    private static var lap: Double { tick * Double(Corona.count) }

    init() {
        super.init(frame: .zero)
        isAccessibilityElement = false
        for _ in 0..<Corona.count {
            let ray = CALayer()
            ray.anchorPoint = CGPoint(x: 0.5, y: 1)
            ray.allowsEdgeAntialiasing = true
            ray.opacity = 0.14
            rays.append(ray)
            layer.addSublayer(ray)
        }
        layer.addSublayer(comet)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(flare)))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func wear(_ palette: Palette) {
        guard palette.isNight != self.palette?.isNight else { return }
        self.palette = palette
        for ray in rays { ray.backgroundColor = palette.cg("sunLight") }
        comet.contents = ArtShelf.image("comet", palette, scale: 3)
    }

    private var half: CGFloat { min(bounds.width, bounds.height) / 2 }

    private func angle(_ index: Int) -> CGFloat { CGFloat(index) * 2 * .pi / CGFloat(Corona.count) }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let width = half * 0.016, near = half * Corona.inner
        for (index, ray) in rays.enumerated() {
            let turn = angle(index)
            ray.cornerRadius = width / 2
            ray.bounds = CGRect(x: 0, y: 0, width: width, height: half * lengths[index])
            ray.position = CGPoint(x: bounds.midX + near * sin(turn), y: bounds.midY - near * cos(turn))
            ray.transform = CATransform3DMakeRotation(turn, 0, 0, 1)
        }
        // ほうき星の頭は、絵の右から 28 の所
        let size = CGSize(width: half * 0.5, height: half * 0.5 / 3)
        comet.bounds = CGRect(origin: .zero, size: size)
        comet.anchorPoint = CGPoint(x: 92.0 / 120, y: 0.5 + near * 0.9 / size.height)
        comet.position = CGPoint(x: bounds.midX, y: bounds.midY)
        comet.transform = CATransform3DMakeRotation(angle(upcoming), 0, 0, 1)
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        run()
    }

    private func run() {
        running?.cancel()
        running = nil
        guard isRunning, window != nil else { return }
        running = Task { [weak self] in
            while !Task.isCancelled {
                self?.advance()
                try? await Task.sleep(for: .seconds(CoronaHost.tick))
            }
        }
    }

    /// すじを 1 本書いて、ほうき星を次へ進める
    private func advance() {
        guard bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ray = rays[upcoming], old = half * lengths[upcoming]
        lengths[upcoming] = Corona.length(peak * Double.random(in: 0.7...1))
        peak = 0
        let tall = half * lengths[upcoming]
        ray.bounds.size.height = tall
        let grow = CASpringAnimation(keyPath: "bounds.size.height"), fade = CAKeyframeAnimation(keyPath: "opacity")
        grow.fromValue = old
        grow.toValue = tall
        grow.damping = 11
        grow.stiffness = 210
        grow.duration = 0.7
        ray.add(grow, forKey: "grow")
        fade.values = [1, 0.62, 0.3, 0.14]
        fade.keyTimes = [0, 0.3, 0.7, 1]
        fade.duration = CoronaHost.lap
        ray.add(fade, forKey: "fade")

        let from = comet.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat ?? angle(upcoming)
        upcoming = (upcoming + 1) % Corona.count
        let to = angle(upcoming), start = from > to + .pi ? from - 2 * .pi : from < to - .pi ? from + 2 * .pi : from
        comet.transform = CATransform3DMakeRotation(to, 0, 0, 1)
        let move = CABasicAnimation(keyPath: "transform.rotation.z")
        move.fromValue = start
        move.toValue = to
        // 次の合図が少し遅れても、止まって見えないようにする
        move.duration = CoronaHost.tick * 1.15
        comet.add(move, forKey: "move")
        CATransaction.commit()
    }

    /// さわると、光が 1 周ふくらむ
    @objc private func flare() {
        for (index, ray) in rays.enumerated() {
            let burst = CAKeyframeAnimation(keyPath: "transform.scale.y")
            burst.values = [1, 1 + 0.14 / max(lengths[index], 0.06), 1]
            burst.keyTimes = [0, 0.35, 1]
            burst.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
            burst.duration = 0.7
            burst.beginTime = CACurrentMediaTime() + Double(index) / Double(Corona.count) * 0.5
            ray.add(burst, forKey: "burst")
        }
    }

    deinit { running?.cancel() }
}
#endif
