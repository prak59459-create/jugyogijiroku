#if canImport(UIKit)
import SwiftUI
import UIKit

/// ページの切り替え。墨のしずくが落ちて、にじんで広がった所から、次のページが見えてくる。
@MainActor
public enum InkTurn {
    private static let seconds = 0.75

    /// 落ちる所（画面に対する割合）、落ちるまでの時間、広がる大きさの割合
    private struct Drop {
        var x: CGFloat
        var y: CGFloat
        var wait: Double
        var size: CGFloat
        var seed: Int
    }

    private static let drops = [
        Drop(x: 0.62, y: 0.42, wait: 0, size: 1.3, seed: 3), Drop(x: 0.26, y: 0.66, wait: 0.1, size: 1, seed: 8),
        Drop(x: 0.86, y: 0.8, wait: 0.16, size: 0.9, seed: 14), Drop(x: 0.2, y: 0.18, wait: 0.2, size: 0.8, seed: 21),
    ]

    /// 上に重ねた墨を返す
    public static func run(_ page: UIView, _ old: UIView, on place: UIView, forward: Bool) -> UIView {
        let size = place.bounds.size, long = hypot(size.width, size.height), sheet = UIView(frame: place.bounds), mask = CALayer()
        sheet.isUserInteractionEnabled = false
        sheet.clipsToBounds = true
        mask.frame = place.bounds
        let ink = Look.shared.palette.cg("sumi")
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            page.layer.mask = nil
            old.removeFromSuperview()
            sheet.removeFromSuperview()
        }
        for drop in drops {
            let center = CGPoint(x: size.width * (forward ? drop.x : 1 - drop.x), y: size.height * drop.y), reach = long * drop.size
            let hole = blot(drop.seed, center), rim = blot(drop.seed, center), haze = blot(drop.seed + 2, center)
            hole.fillColor = CGColor(gray: 0, alpha: 1)
            mask.addSublayer(hole)
            // ふちに残る、濃い墨と、うすいにじみ
            rim.fillColor = nil
            rim.strokeColor = ink.copy(alpha: 0.85)
            haze.fillColor = nil
            haze.strokeColor = ink.copy(alpha: 0.28)
            sheet.layer.addSublayer(haze)
            sheet.layer.addSublayer(rim)
            for (part, line) in [(hole, 0.0), (rim, 7.0), (haze, 34.0)] { spread(part, to: reach / 100, wait: drop.wait, line: line) }
        }
        page.layer.mask = mask
        place.addSubview(sheet)
        let fading = CAKeyframeAnimation(keyPath: "opacity")
        fading.values = [1, 1, 0]
        fading.keyTimes = [0, 0.45, 1]
        fading.duration = seconds
        sheet.layer.opacity = 0
        sheet.layer.add(fading, forKey: "fade")
        CATransaction.commit()
        return sheet
    }

    /// 半径 100 の、ふちのぎざぎざしたしみ
    private static func blot(_ seed: Int, _ center: CGPoint) -> CAShapeLayer {
        let shape = CAShapeLayer()
        shape.path = edge(seed)
        shape.position = center
        return shape
    }

    /// 紙にしみた墨のふち。大きなうねりに、細かいひげが出る。
    private static func edge(_ seed: Int) -> CGPath {
        let big = Wobble(seed, every: 7), middle = Wobble(seed + 1, every: 2.4), fine = Wobble(seed + 2, every: 0.8)
        var points: [CGPoint] = []
        for index in 0..<128 {
            let angle = Double(index) / 128 * 2 * .pi, place = Double(index)
            // 1 周して、つながるようにする
            let join = min(1, Double(min(index, 128 - index)) / 6)
            let radius = 100 + (big.at(place) * 7 + middle.at(place) * 3.4 + max(fine.at(place), 0) * 4.2) * join
            points.append(CGPoint(x: cos(angle) * radius, y: sin(angle) * radius))
        }
        return Fude.ring(points).cgPath
    }

    /// しずくが落ちてから、広がる。線の太さは、広がっても変わらないようにする。
    private static func spread(_ layer: CAShapeLayer, to scale: CGFloat, wait: Double, line: Double) {
        let steps = 24, grow = CAKeyframeAnimation(keyPath: "transform.scale"), thin = CAKeyframeAnimation(keyPath: "lineWidth")
        let sizes: [Double] = (0...steps).map { step in
            let time = Double(step) / Double(steps)
            // 落ちた時にぱっと開き、少し止まってから、一気に広がる
            let first = 0.05 * (1 - pow(1 - min(time / 0.22, 1), 3)), rest = pow(max(time - 0.12, 0) / 0.88, 2.1)
            return max(Double(scale) * (first + 0.95 * rest), 0.001)
        }
        grow.values = sizes
        thin.values = sizes.map { line / $0 }
        for motion in [grow, thin] {
            motion.duration = seconds - wait
            motion.beginTime = CACurrentMediaTime() + wait
            motion.fillMode = .both
            motion.isRemovedOnCompletion = false
        }
        layer.add(grow, forKey: "grow")
        if line > 0 { layer.add(thin, forKey: "thin") }
    }
}
#endif
