import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 巻いたテープの計算。長さの単位は、320×204 で描いたカセットの絵の 1。
public enum Reel {
    /// 何も巻いていない時と、全部巻いた時の半径
    static let empty = 24.0, full = 60.0
    /// テープの速さは、1 秒に 4.76 cm
    static let speed = 129.8

    /// 全体の share だけ巻いた時の半径。巻いた所の広さは、テープの長さに比例する。
    public static func radius(_ share: Double) -> Double { (empty * empty + (full * full - empty * empty) * min(max(share, 0), 1)).squareRoot() }
}

/// カセット。左から右へテープが送られて、巻きの太さが変わる。
public struct Cassette: View {
    /// ラベルに書く題
    var title: String
    /// 「A」か「B」
    var side: String
    /// 右に小さく書く長さ
    var length: String
    /// 左から右へ送ったテープの割合
    var done: Double
    var isRunning: Bool

    public init(title: String, side: String, length: String, done: Double, isRunning: Bool) {
        self.title = title
        self.side = side
        self.length = length
        self.done = done
        self.isRunning = isRunning
    }

    public static let size = CGSize(width: 320, height: 204)

    public var body: some View {
        GeometryReader { place in
            let zoom = place.size.width / Cassette.size.width
            ZStack(alignment: .topLeading) {
                reels(zoom)
                label(zoom).allowsHitTesting(false)
            }
        }
        .aspectRatio(Cassette.size, contentMode: .fit)
    }

    @ViewBuilder private func reels(_ zoom: CGFloat) -> some View {
        #if canImport(UIKit)
        if Look.shared.moves { LiveReels(done: done, isRunning: isRunning, palette: Look.shared.palette) } else { ReelPicture(done: done, zoom: zoom) }
        #else
        ReelPicture(done: done, zoom: zoom)
        #endif
    }

    private func label(_ zoom: CGFloat) -> some View {
        let dark: Color = Paper.named("dark")
        return VStack(spacing: 2 * zoom) {
            HStack(spacing: 8 * zoom) {
                Text(side).font(Look.shared.wide(17 * zoom)).foregroundStyle(Paper.named("paper"))
                    .frame(width: 24 * zoom, height: 24 * zoom).background(dark, in: .rect(cornerRadius: 4 * zoom))
                Text(title).font(Look.shared.pop(19.5 * zoom)).minimumScaleFactor(0.5)
                Spacer(minLength: 0)
                Text(length).font(Look.shared.wide(11 * zoom)).fixedSize()
            }
            .lineLimit(1).foregroundStyle(dark)
            .frame(height: 25 * zoom)
            Paper.named("labelRule").frame(height: max(zoom, 0.8)).padding(.leading, 32 * zoom)
        }
        .frame(width: 261 * zoom)
        .offset(x: 29 * zoom, y: 22 * zoom)
        // 絵の中の字なので、iPad の文字の大きさに合わせない
        .dynamicTypeSize(.large)
    }
}

/// 動かさない時のカセット
private struct ReelPicture: View {
    var done: Double
    var zoom: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Paper.named("glass")
                pack(1 - done).position(x: -29 * zoom, y: 20 * zoom)
                pack(done).position(x: 107 * zoom, y: 20 * zoom)
            }
            .frame(width: 78 * zoom, height: 40 * zoom).clipped()
            .offset(x: 121 * zoom, y: 74 * zoom)
            ArtImage("cassette.body").frame(width: 320 * zoom, height: 204 * zoom)
            hub(20).offset(x: 72 * zoom, y: 74 * zoom)
            hub(-12).offset(x: 208 * zoom, y: 74 * zoom)
        }
    }

    private func pack(_ share: Double) -> some View {
        let wide = CGFloat(Reel.radius(share)) * 2 * zoom
        return ArtImage("pack").frame(width: wide, height: wide)
    }

    private func hub(_ turn: Double) -> some View { ArtImage("hub").frame(width: 40 * zoom, height: 40 * zoom).rotationEffect(.degrees(turn)) }
}

#if canImport(UIKit)
private struct LiveReels: UIViewRepresentable {
    var done: Double
    var isRunning: Bool
    var palette: Palette

    func makeUIView(context: Context) -> ReelHost { ReelHost() }

    func updateUIView(_ host: ReelHost, context: Context) {
        host.wear(palette)
        host.show(done: done, isRunning: isRunning)
    }
}

/// 動くカセット。軸の回る速さは、巻きの太さで決まる。指で横になぞると、テープを送れる。窓をたたくと、だれかがのぞく。
final class ReelHost: UIView, UIGestureRecognizerDelegate {
    private let pane = CALayer(), shell = CALayer(), guest = CALayer()
    /// 左と右の、巻いたテープ
    private let packs = [CALayer(), CALayer()]
    /// 指で送った分だけ回す層と、その中で回り続ける軸の絵
    private let hubs = [CALayer(), CALayer()], teeth = [CALayer(), CALayer()]
    private var done = 0.0
    private var isRunning = false
    private var tone: Bool?
    /// 指で送ったテープの割合
    private var pull = 0.0
    private var link: CADisplayLink?
    /// 戻し始めた時刻と、その時の pull
    private var letGo = (time: 0.0, pull: 0.0)
    /// 今の速さを決めた時の半径
    private var spun: [Double] = [0, 0]
    /// のぞきに来た回数
    private var visits = 0

    /// 指で端から端までなぞった時に送る長さと、テープ全体の長さ（どちらも、見やすいように本物より短くした）
    private static let stroke = 1250.0, whole = 2500.0
    private static let places: [CGFloat] = [92, 228]

    init() {
        super.init(frame: .zero)
        isAccessibilityElement = false
        pane.masksToBounds = true
        for pack in packs { pane.addSublayer(pack) }
        pane.addSublayer(guest)
        layer.addSublayer(pane)
        layer.addSublayer(shell)
        for (hub, tooth) in zip(hubs, teeth) {
            hub.addSublayer(tooth)
            layer.addSublayer(hub)
        }
        teeth[1].transform = CATransform3DMakeRotation(-0.35, 0, 0, 1)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(wind))
        pan.delegate = self
        addGestureRecognizer(pan)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(peek)))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func wear(_ palette: Palette) {
        guard palette.isNight != tone else { return }
        tone = palette.isNight
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pane.backgroundColor = palette.cg("glass")
        shell.contents = ArtShelf.image("cassette.body", palette, scale: 4)
        guest.contents = ArtShelf.image("peek", palette, scale: 5)
        for pack in packs { pack.contents = ArtShelf.image("pack", palette, scale: 4) }
        for tooth in teeth { tooth.contents = ArtShelf.image("hub", palette, scale: 5) }
        CATransaction.commit()
    }

    func show(done: Double, isRunning: Bool) {
        let isNew = done != self.done, wasRunning = self.isRunning
        self.done = done
        self.isRunning = isRunning
        if isNew { place(over: 0.6) }
        if isRunning != wasRunning || isNew { spin() }
    }

    private var zoom: CGFloat { bounds.width / Cassette.size.width }

    /// 送った後の、左と右の巻きの半径
    private var radii: [Double] {
        let share = min(max(done + pull, 0), 1)
        return [Reel.radius(1 - share), Reel.radius(share)]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shell.frame = CGRect(x: 0, y: 0, width: 320 * zoom, height: 204 * zoom)
        pane.frame = CGRect(x: 121 * zoom, y: 74 * zoom, width: 78 * zoom, height: 40 * zoom)
        guest.bounds = CGRect(x: 0, y: 0, width: 50 * zoom, height: 50 * zoom)
        guest.position = CGPoint(x: 39 * zoom, y: 70 * zoom)
        for index in 0..<2 {
            hubs[index].bounds = CGRect(x: 0, y: 0, width: 40 * zoom, height: 40 * zoom)
            hubs[index].position = CGPoint(x: ReelHost.places[index] * zoom, y: 94 * zoom)
            teeth[index].bounds = hubs[index].bounds
            teeth[index].position = CGPoint(x: 20 * zoom, y: 20 * zoom)
        }
        CATransaction.commit()
        place(over: 0)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        spun = [0, 0]
        if window == nil { stopLink() } else { spin() }
    }

    /// 巻いたテープの大きさを合わせる
    private func place(over seconds: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(seconds == 0)
        CATransaction.setAnimationDuration(seconds)
        for (index, radius) in radii.enumerated() {
            let wide = CGFloat(radius) * 2 * zoom
            packs[index].bounds = CGRect(x: 0, y: 0, width: wide, height: wide)
            packs[index].position = CGPoint(x: (ReelHost.places[index] - 121) * zoom, y: 20 * zoom)
        }
        CATransaction.commit()
    }

    /// 軸を回し続ける。半径が変わったら、速さを合わせ直す。どちらの軸も、左回り。
    private func spin() {
        for (index, tooth) in teeth.enumerated() {
            let radius = radii[index]
            if isRunning, window != nil, abs(radius - spun[index]) < radius * 0.03, tooth.animation(forKey: "spin") != nil { continue }
            let here = tooth.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double ?? 0
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            tooth.removeAnimation(forKey: "spin")
            tooth.transform = CATransform3DMakeRotation(CGFloat(here), 0, 0, 1)
            CATransaction.commit()
            guard isRunning, window != nil else { continue }
            spun[index] = radius
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = here
            turn.toValue = here - 2 * .pi
            turn.duration = 2 * .pi * radius / Reel.speed
            turn.repeatCount = .infinity
            // ほかのアプリへ移って戻っても、止まらないようにする
            turn.isRemovedOnCompletion = false
            tooth.add(turn, forKey: "spin")
        }
    }

    // MARK: 指で送る

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return true }
        // 上下に動かした時は、画面を送る
        let speed = pan.velocity(in: self)
        return abs(speed.x) > abs(speed.y)
    }

    @objc private func wind(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began: stopLink()
        case .changed:
            move(by: Double(pan.translation(in: self).x / max(bounds.width, 1)) * ReelHost.stroke / ReelHost.whole)
            pan.setTranslation(.zero, in: self)
        case .ended, .cancelled, .failed:
            letGo = (time: CACurrentMediaTime(), pull: pull)
            let link = CADisplayLink(target: self, selector: #selector(rewind))
            link.add(to: .main, forMode: .common)
            self.link = link
        default: break
        }
    }

    /// 割合で step だけ送り、その長さの分だけ軸を回す
    private func move(by step: Double) {
        let before = min(max(done + pull, 0), 1), after = min(max(before + step, 0), 1), length = (after - before) * ReelHost.whole
        pull = after - done
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, radius) in radii.enumerated() { hubs[index].transform = CATransform3DRotate(hubs[index].transform, CGFloat(-length / radius), 0, 0, 1) }
        CATransaction.commit()
        place(over: 0)
    }

    /// 指をはなすと、今の所まで巻き戻す
    @objc private func rewind(_ link: CADisplayLink) {
        let time = min((CACurrentMediaTime() - letGo.time) / 0.95, 1), rest = pow(1 - time, 3)
        move(by: letGo.pull * rest - pull)
        if time >= 1 { stopLink() }
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    // MARK: 窓をたたく

    /// ハムスターが窓から顔を出して、左右を見て、引っこむ
    @objc private func peek(_ tap: UITapGestureRecognizer) {
        guard guest.animation(forKey: "peek") == nil else { return }
        visits += 1
        let x = (visits % 3 == 0 ? 26 : visits % 3 == 1 ? 39 : 52) * zoom, low = 70 * zoom, high = 26 * zoom
        guest.position.x = x
        let rise = CAKeyframeAnimation(keyPath: "position.y"), look = CAKeyframeAnimation(keyPath: "position.x"), tilt = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        rise.values = [low, high - 3 * zoom, high, high, high - 2 * zoom, low]
        rise.keyTimes = [0, 0.1, 0.15, 0.84, 0.88, 1]
        let paces: [CAMediaTimingFunctionName] = [.easeOut, .easeInEaseOut, .linear, .easeOut, .easeIn]
        rise.timingFunctions = paces.map { CAMediaTimingFunction(name: $0) }
        look.values = [x, x, x - 5 * zoom, x - 5 * zoom, x + 5 * zoom, x + 5 * zoom, x]
        look.keyTimes = [0, 0.24, 0.3, 0.45, 0.54, 0.7, 0.78]
        tilt.values = [0.0, 0.0, -0.1, -0.1, 0.1, 0.1, 0.0]
        tilt.keyTimes = look.keyTimes
        for move in [rise, look, tilt] { move.duration = 2.4 }
        guest.add(rise, forKey: "peek")
        guest.add(look, forKey: "look")
        guest.add(tilt, forKey: "tilt")
    }
}
#endif
