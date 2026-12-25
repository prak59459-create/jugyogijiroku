#if canImport(UIKit)
import SwiftUI
import UIKit

/// ページの切り替え。前のページの写真の上に新しいページを置き、デザインごとのやり方で見せる。
@MainActor
public enum PageTurn {
    /// old は前のページの写真で、終わったら外す。forward は、右のページへ進む時。
    public static func run(to page: UIView, over old: UIView, forward: Bool) {
        guard Look.shared.moves, page.bounds.width > 0 else { return old.removeFromSuperview() }
        switch Look.shared.design {
        case .board: wipe(page, old, forward: forward)
        default:
            page.alpha = 0
            UIView.animate(withDuration: 0.2) { page.alpha = 1 } completion: { _ in old.removeFromSuperview() }
        }
    }

    /// 黒板消しで拭いた所から、次のページが出てくる
    private static func wipe(_ page: UIView, _ old: UIView, forward: Bool) {
        let size = page.bounds.size, thick = size.height * 0.44, seconds = 0.62
        let path = UIBezierPath()
        path.move(to: CGPoint(x: -thick * 0.4, y: size.height * 0.2))
        path.addCurve(to: CGPoint(x: size.width * 0.96, y: size.height * 0.2), controlPoint1: CGPoint(x: size.width * 0.3, y: size.height * 0.06), controlPoint2: CGPoint(x: size.width * 0.7, y: size.height * 0.08))
        path.addCurve(to: CGPoint(x: size.width * 0.04, y: size.height * 0.54), controlPoint1: CGPoint(x: size.width * 1.12, y: size.height * 0.4), controlPoint2: CGPoint(x: size.width * 0.36, y: size.height * 0.42))
        path.addCurve(to: CGPoint(x: size.width * 1.1, y: size.height * 0.86), controlPoint1: CGPoint(x: -size.width * 0.12, y: size.height * 0.74), controlPoint2: CGPoint(x: size.width * 0.5, y: size.height * 0.8))
        if !forward { path.apply(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: size.width, ty: 0)) }

        let mask = CAShapeLayer()
        mask.path = path.cgPath
        mask.fillColor = nil
        mask.strokeColor = UIColor.black.cgColor
        mask.lineWidth = thick
        mask.lineCap = .round
        mask.lineJoin = .round
        page.layer.mask = mask

        let eraser = UIImageView(image: ArtShelf.image("eraser", Look.shared.palette, scale: 2).map { UIImage(cgImage: $0, scale: 2, orientation: .up) })
        eraser.frame = CGRect(x: 0, y: 0, width: 210, height: 93)
        page.superview?.addSubview(eraser)

        let curve = CAMediaTimingFunction(controlPoints: 0.4, 0.05, 0.5, 1)
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            page.layer.mask = nil
            eraser.removeFromSuperview()
            old.removeFromSuperview()
        }
        let wiping = CABasicAnimation(keyPath: "strokeEnd")
        wiping.fromValue = 0
        wiping.toValue = 1
        wiping.duration = seconds
        wiping.timingFunction = curve
        mask.add(wiping, forKey: "wipe")
        let moving = CAKeyframeAnimation(keyPath: "position")
        moving.path = path.cgPath
        moving.calculationMode = .paced
        moving.duration = seconds
        moving.timingFunction = curve
        eraser.layer.add(moving, forKey: "move")
        eraser.layer.position = CGPoint(x: forward ? size.width * 1.4 : -size.width * 0.4, y: size.height)
        CATransaction.commit()
    }
}
#endif
