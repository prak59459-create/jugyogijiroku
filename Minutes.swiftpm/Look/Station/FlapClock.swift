import MinutesArt
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 反転フラップの時計。変わった数字の札だけが、ぱたんと倒れる。
struct FlapClock: View {
    var text: String

    var body: some View {
        // 1 時間をこえると、数字が増えるので小さくする
        let isLong = text.count > 5, width: CGFloat = isLong ? 60 : 80, height = width * 102 / 72
        HStack(spacing: isLong ? 5 : 7) {
            ForEach(Array(text.enumerated()), id: \.offset) { item in
                if item.element == Character(":") { FlapColon(size: width * 0.15) } else { FlapDigit(name: "flap.\(item.element)").frame(width: width, height: height) }
            }
        }
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity)
        .background { StationPlate(radius: 12) }
    }
}

private struct FlapColon: View {
    var size: CGFloat

    var body: some View {
        VStack(spacing: size * 1.4) {
            dot
            dot
        }
        .padding(.horizontal, size * 0.3)
    }

    private var dot: some View { RoundedRectangle(cornerRadius: size * 0.22).fill(Paper.named("led")).frame(width: size, height: size) }
}

private struct FlapDigit: View {
    /// 絵の名前
    var name: String

    var body: some View {
        #if canImport(UIKit)
        if Look.shared.moves { LiveFlap(name: name, palette: Look.shared.palette) } else { ArtImage(name) }
        #else
        ArtImage(name)
        #endif
    }
}

#if canImport(UIKit)
private struct LiveFlap: UIViewRepresentable {
    var name: String
    var palette: Palette

    func makeUIView(context: Context) -> FlapHost { FlapHost() }
    func updateUIView(_ host: FlapHost, context: Context) { host.show(name, palette) }
}

/// 札の上半分と下半分。変わる時は、前の数字の上半分が手前に倒れて、次の数字の下半分になる。
private final class FlapHost: UIView {
    private let upper = CALayer(), lower = CALayer(), leaf = CATransformLayer(), front = CALayer(), back = CALayer()
    private let frontShade = CALayer(), backShade = CALayer()
    private var image: CGImage?
    private var key = ""
    private static let seconds = 0.36

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.sublayerTransform.m34 = -1 / 520
        let top = CGRect(x: 0, y: 0, width: 1, height: 0.5), bottom = CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        for (part, place) in [(upper, top), (lower, bottom), (front, top), (back, bottom)] {
            part.contentsRect = place
            part.allowsEdgeAntialiasing = true
        }
        front.isDoubleSided = false
        back.isDoubleSided = false
        back.transform = CATransform3DMakeRotation(.pi, 1, 0, 0)
        for shade in [frontShade, backShade] {
            shade.backgroundColor = UIColor.black.cgColor
            shade.opacity = 0
        }
        front.addSublayer(frontShade)
        back.addSublayer(backShade)
        leaf.addSublayer(front)
        leaf.addSublayer(back)
        leaf.isHidden = true
        layer.addSublayer(upper)
        layer.addSublayer(lower)
        layer.addSublayer(leaf)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func show(_ name: String, _ palette: Palette) {
        let key = "\(palette.isNight) \(name)"
        guard key != self.key else { return }
        let isFirst = self.key.isEmpty
        self.key = key
        let old = image, next = ArtShelf.image(name, palette, scale: 3)
        image = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        upper.contents = next
        if isFirst || window == nil {
            lower.contents = next
        } else {
            lower.contents = old
            front.contents = old
            back.contents = next
            fall(to: key)
        }
        CATransaction.commit()
    }

    /// 札を倒す。倒れ終わったら、下半分を次の数字にする。
    private func fall(to key: String) {
        leaf.isHidden = false
        leaf.removeAllAnimations()
        let turn = CAKeyframeAnimation(keyPath: "transform.rotation.x")
        turn.values = [0, -Double.pi, -Double.pi * 0.955, -Double.pi]
        turn.keyTimes = [0, 0.72, 0.86, 1]
        turn.timingFunctions = [CAMediaTimingFunction(controlPoints: 0.5, 0, 0.9, 0.7), CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn)]
        turn.duration = FlapHost.seconds
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.key == key else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.lower.contents = self.image
            self.leaf.isHidden = true
            CATransaction.commit()
        }
        leaf.add(turn, forKey: "fall")
        for (shade, values) in [(frontShade, [0, 0.55, 0.55]), (backShade, [0.55, 0.55, 0])] {
            let dim = CAKeyframeAnimation(keyPath: "opacity")
            dim.values = values
            dim.keyTimes = [0, 0.4, 0.75]
            dim.duration = FlapHost.seconds
            shade.add(dim, forKey: "dim")
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let half = CGSize(width: bounds.width, height: bounds.height / 2), box = CGRect(origin: .zero, size: half)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        upper.frame = box
        lower.frame = CGRect(x: 0, y: half.height, width: half.width, height: half.height)
        leaf.bounds = box
        leaf.anchorPoint = CGPoint(x: 0.5, y: 1)
        leaf.position = CGPoint(x: bounds.midX, y: half.height)
        for part in [front, back, frontShade, backShade] {
            part.bounds = box
            part.position = CGPoint(x: box.midX, y: box.midY)
        }
        CATransaction.commit()
    }
}
#endif
