#if canImport(UIKit)
import SwiftUI
import UIKit

/// ページの切り替え。地面の下の遠い軸のまわりを、星空ごと回して、次の図を運んでくる。
@MainActor
public enum SkyTurn {
    private static let seconds = 0.8
    /// 2 枚の図の間の角度
    private static let gap = 58.0

    /// old と page の後ろに置いた星空を返す
    public static func run(_ page: UIView, _ old: UIView, on place: UIView, forward: Bool) -> UIView {
        let size = place.bounds.size, far = size.height * 1.05 + size.width * 0.32
        let sky = UIView(frame: place.bounds), trails = CALayer()
        sky.isUserInteractionEnabled = false
        sky.backgroundColor = UIColor(cgColor: Look.shared.palette.cg("skyEdge"))
        trails.contents = SkyTrails.image(size, far: far)
        trails.frame = place.bounds.insetBy(dx: -size.width * 0.25, dy: -size.height * 0.25)
        sky.layer.addSublayer(trails)
        place.insertSubview(sky, at: 0)
        let clips = place.clipsToBounds, line = Look.shared.palette.cg("margin")
        place.clipsToBounds = true
        for part in [page.layer, old.layer] {
            part.borderWidth = 1.5
            part.borderColor = line
        }

        let way: Double = forward ? 1 : -1
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            place.clipsToBounds = clips
            page.layer.borderWidth = 0
            sky.removeFromSuperview()
            old.removeFromSuperview()
        }
        // 進む時は、右から次の図がのぼり、前の図は左へ沈む
        turn(page.layer, from: way * gap, to: 0, around: far)
        turn(old.layer, from: 0, to: -way * gap, around: far)
        // 星は遠くにあるので、図よりゆっくり動く
        turn(trails, from: way * gap * 0.19, to: -way * gap * 0.03, around: far)
        old.layer.transform = rotation(-way * gap, around: far)
        let fading = CAKeyframeAnimation(keyPath: "opacity")
        fading.values = [0, 1, 1, 0]
        fading.keyTimes = [0, 0.14, 0.7, 1]
        fading.duration = seconds
        trails.opacity = 0
        trails.add(fading, forKey: "fade")
        CATransaction.commit()
        return sky
    }

    /// 層のまん中から下へ far 進んだ所を軸にした回転
    private static func rotation(_ degrees: Double, around far: CGFloat) -> CATransform3D {
        let turned = CATransform3DMakeRotation(degrees * .pi / 180, 0, 0, 1)
        return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(0, -far, 0), turned), CATransform3DMakeTranslation(0, far, 0))
    }

    private static func turn(_ layer: CALayer, from: Double, to: Double, around far: CGFloat) {
        let steps = 40, move = CAKeyframeAnimation(keyPath: "transform")
        move.values = (0...steps).map { step -> NSValue in
            NSValue(caTransform3D: rotation(from + (to - from) * ease(Double(step) / Double(steps)), around: far))
        }
        move.duration = seconds
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        layer.add(move, forKey: "sky")
    }

    /// ゆっくり動き出し、ゆっくり止まる
    private static func ease(_ time: Double) -> Double {
        let half = time < 0.42 ? pow(time / 0.42, 2.4) * 0.42 : 1 - pow((1 - time) / 0.58, 2.8) * 0.58
        return min(max(half, 0), 1)
    }
}

/// 長い間シャッターを開けて写したような、星の流れ
@MainActor
private enum SkyTrails {
    private static var last: (key: String, image: CGImage)?

    /// 画面より上下左右に 4 分の 1 ずつ広い絵。軸は、画面のまん中から下へ far 進んだ所。
    static func image(_ size: CGSize, far: CGFloat) -> CGImage? {
        let key = "\(Look.shared.isNight) \(size)"
        if let last, last.key == key { return last.image }
        let palette = Look.shared.palette, wide = CGSize(width: size.width * 1.5, height: size.height * 1.5), format = UIGraphicsImageRendererFormat()
        format.scale = 1.5
        let image = UIGraphicsImageRenderer(size: wide, format: format).image { context in
            draw(in: context.cgContext, palette, axis: CGPoint(x: wide.width / 2, y: wide.height / 2 + far), size)
        }
        guard let picture = image.cgImage else { return nil }
        last = (key: key, image: picture)
        return picture
    }

    private static func draw(in context: CGContext, _ palette: Palette, axis: CGPoint, _ size: CGSize) {
        let colors = ["star", "star", "starBlue", "starGold"], low = axis.y - size.height * 1.5
        var dice = Dice(31)
        context.setLineCap(.round)
        for index in 0..<230 {
            let radius = low + CGFloat(dice.roll()) * size.height * 1.7, start = -Double.pi / 2 + dice.shake(0.95), sweep = 0.04 + dice.roll() * 0.17, isBright = index % 6 == 0
            context.setStrokeColor(palette.cg(colors[index % 4]).copy(alpha: isBright ? 0.95 : 0.25 + dice.roll() * 0.4) ?? palette.cg("star"))
            context.setLineWidth(isBright ? 2.4 : 1.1)
            context.addArc(center: axis, radius: radius, startAngle: start, endAngle: start + sweep, clockwise: false)
            context.strokePath()
        }
    }
}
#endif
