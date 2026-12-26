import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 声の大きさを、車窓を流れる町の高さで見せる。声が大きいほど、高い建物が建つ。
public struct CityWindow: View {
    var level: Double
    var isRunning: Bool

    public init(level: Double, isRunning: Bool) {
        self.level = level
        self.isRunning = isRunning
    }

    public var body: some View {
        view
            .clipShape(.rect(cornerRadius: 17))
            .overlay {
                ZStack {
                    RoundedRectangle(cornerRadius: 17).strokeBorder(Color.black.opacity(0.35), lineWidth: 1.5)
                    RoundedRectangle(cornerRadius: 22).strokeBorder(LinearGradient(colors: [Paper.named("steelLight"), Paper.named("steel")], startPoint: .top, endPoint: .bottom), lineWidth: 6).padding(-6)
                    RoundedRectangle(cornerRadius: 24).strokeBorder(Paper.named("steelDark"), lineWidth: 2).padding(-8)
                }
            }
            .padding(8)
            .frame(height: 128)
    }

    @ViewBuilder private var view: some View {
        #if canImport(UIKit)
        if Look.shared.moves {
            LiveCity(level: level, isRunning: isRunning, palette: Look.shared.palette)
        } else {
            CityPicture()
        }
        #else
        CityPicture()
        #endif
    }
}

/// 空、遠くの山、線路ぎわの高さ
private enum City {
    /// 地面の高さ
    static let ground: CGFloat = 18
    /// 建物の絵の大きさ
    static let house = CGSize(width: 30, height: 116)
    static let kinds = 13

    /// 建物の、地面から出ている高さ
    static func height(_ level: Double, in height: CGFloat) -> CGFloat { 13 + CGFloat(min(max(level, 0), 1)) * (height - ground - 19) }
}

/// 動かさない時の車窓
private struct CityPicture: View {
    var body: some View {
        GeometryReader { place in
            let size = place.size, floor = size.height - City.ground
            LinearGradient(colors: [Paper.named("sky"), Paper.named("skyLow")], startPoint: .top, endPoint: .bottom)
            Circle().fill(Paper.named("sun")).frame(width: 26, height: 26).position(x: size.width - 70, y: 28)
            ArtTiling(name: "tile.far").frame(width: size.width, height: 70).position(x: size.width / 2, y: floor - 34)
            ForEach(0..<Int(size.width / 27), id: \.self) { index in
                let level = 0.34 + 0.3 * sin(Double(index) * 0.7) + 0.22 * sin(Double(index) * 2.3)
                ArtImage("house.\((index * 7) % City.kinds)").frame(width: City.house.width, height: City.house.height)
                    .position(x: 14 + CGFloat(index) * 27, y: floor - City.height(level, in: size.height) + City.house.height / 2)
            }
            ArtTiling(name: "tile.bank").frame(width: size.width, height: 20).position(x: size.width / 2, y: size.height - 8)
            CityGlare().fill(Color.white.opacity(0.12))
        }
    }
}

/// ガラスに映る光
private struct CityGlare: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (left, wide) in [(0.03, 0.12), (0.18, 0.035)] {
            let x = rect.width * left, width = rect.width * wide, lean = rect.height * 0.62
            path.addLines([CGPoint(x: x + lean, y: 0), CGPoint(x: x + lean + width, y: 0), CGPoint(x: x + width, y: rect.height), CGPoint(x: x, y: rect.height)])
            path.closeSubpath()
        }
        return path
    }
}

#if canImport(UIKit)
private struct LiveCity: UIViewRepresentable {
    var level: Double
    var isRunning: Bool
    var palette: Palette

    func makeUIView(context: Context) -> CityHost { CityHost() }

    func updateUIView(_ host: CityHost, context: Context) {
        host.wear(palette)
        host.peak = max(host.peak, level)
        host.isRunning = isRunning
    }
}

/// 町を流す。0.24 秒ごとに建物を 1 つ足し、その間の動きは Core Animation に任せる。
private final class CityHost: UIView {
    /// 前に建物を足してから、いちばん大きかった声
    var peak: Double = 0
    var isRunning = false { didSet { if isRunning != oldValue { run() } } }

    private let sky = CAGradientLayer(), sun = CALayer(), far = CALayer(), town = CALayer(), bank = CALayer(), near = CALayer(), glare = CAShapeLayer()
    private var palette: Palette?
    private var running: Task<Void, Never>?
    private var isFilled = false
    /// 足した建物の数と、最後に使った絵
    private var count = 0
    private var last = -1
    private static let tick = 0.24, step: CGFloat = 25

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
        for part in [sky, sun, far, town, bank, near, glare] { layer.addSublayer(part) }
        glare.fillColor = UIColor.white.withAlphaComponent(0.13).cgColor
        for part in [far, town, bank, near] { part.anchorPoint = .zero }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func wear(_ palette: Palette) {
        guard palette.isNight != self.palette?.isNight else { return }
        self.palette = palette
        sky.colors = [palette.cg("sky"), palette.cg("skyLow")]
        sun.backgroundColor = palette.cg("sun")
        isFilled = false
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sky.frame = bounds
        sun.frame = CGRect(x: bounds.width - 84, y: 14, width: 26, height: 26)
        sun.cornerRadius = 13
        glare.path = CityGlare().path(in: bounds).cgPath
        if !isFilled || far.bounds.width != bounds.width { fill() }
        CATransaction.commit()
    }

    /// 初めの町を並べる
    private func fill() {
        guard let palette, bounds.width > 0 else { return }
        isFilled = true
        for part in [far, town, bank, near] {
            part.sublayers = nil
            part.removeAllAnimations()
            part.position = .zero
        }
        far.bounds = CGRect(origin: .zero, size: bounds.size)
        let floor = bounds.height - City.ground
        lay("tile.far", 480, 70, on: far, y: floor - 69, palette)
        lay("tile.bank", 120, 20, on: bank, y: bounds.height - 19, palette)
        count = 0
        // 右の端は少し空けて、新しい建物が建つ所を見せる
        for _ in 0..<max(Int(bounds.width / CityHost.step) - 2, 1) { add(level: 0.06 + 0.1 * Double.random(in: 0...1), rises: false) }
    }

    /// 横につながる絵を、画面の幅に 1 枚足した数だけ並べる
    private func lay(_ name: String, _ width: CGFloat, _ height: CGFloat, on part: CALayer, y: CGFloat, _ palette: Palette) {
        let image = ArtShelf.image(name, palette, scale: 2)
        for index in 0...Int(bounds.width / width) + 1 {
            let tile = CALayer()
            tile.contents = image
            tile.frame = CGRect(x: CGFloat(index) * width, y: y, width: width, height: height)
            part.addSublayer(tile)
        }
    }

    /// 建物を 1 つ、右の端に建てる
    private func add(level: Double, rises: Bool) {
        guard let palette else { return }
        var kind = Int.random(in: 0..<City.kinds)
        if kind == last { kind = (kind + 5) % City.kinds }
        last = kind
        let house = CALayer(), floor = bounds.height - City.ground, top = floor - City.height(level, in: bounds.height)
        house.contents = ArtShelf.image("house.\(kind)", palette, scale: 2)
        house.bounds = CGRect(origin: .zero, size: City.house)
        house.anchorPoint = CGPoint(x: 0.5, y: 0)
        house.position = CGPoint(x: CGFloat(count) * CityHost.step + 12, y: top)
        town.addSublayer(house)
        count += 1
        if rises {
            let grow = CASpringAnimation(keyPath: "position.y")
            grow.fromValue = floor
            grow.toValue = top
            grow.damping = 13
            grow.stiffness = 190
            grow.duration = 0.6
            house.add(grow, forKey: "rise")
        }
        while let first = town.sublayers?.first, first.position.x < CGFloat(count) * CityHost.step - bounds.width - 120 { first.removeFromSuperlayer() }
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
                try? await Task.sleep(for: .seconds(CityHost.tick))
            }
        }
    }

    private func advance() {
        guard isFilled else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        add(level: peak * Double.random(in: 0.82...1), rises: true)
        peak = 0
        slide(town, by: CityHost.step, wrap: nil)
        slide(far, by: CityHost.step * 0.08, wrap: 480)
        slide(bank, by: CityHost.step * 1.5, wrap: 120)
        slide(near, by: CityHost.step * 1.5, wrap: nil)
        if count % 13 == 0 { addPole() }
        CATransaction.commit()
    }

    /// 手前を通りすぎる、電線の柱
    private func addPole() {
        guard let palette else { return }
        let pole = CALayer()
        pole.contents = ArtShelf.image("pole", palette, scale: 2)
        pole.frame = CGRect(x: bounds.width + 40 - near.position.x, y: bounds.height - 114, width: 60, height: 116)
        near.addSublayer(pole)
        while let first = near.sublayers?.first, first.frame.maxX + near.position.x < -80 { first.removeFromSuperlayer() }
    }

    /// 次に足す時まで、同じ速さで左へ流す。wrap ごとに同じ絵なら、その分だけ戻しても見た目は変わらない。
    private func slide(_ part: CALayer, by distance: CGFloat, wrap: CGFloat?) {
        var from = part.presentation()?.position.x ?? part.position.x, to = part.position.x - distance
        if let wrap, to < -wrap {
            from += wrap
            to += wrap
        }
        part.position.x = to
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = from
        move.toValue = to
        // 次の合図が少し遅れても、止まって見えないようにする
        move.duration = CityHost.tick * 1.12
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        part.add(move, forKey: "slide")
    }

    deinit { running?.cancel() }
}
#endif
