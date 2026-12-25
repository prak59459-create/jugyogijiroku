#if canImport(UIKit)
import SwiftUI
import UIKit

/// ページの切り替え。前のページの写真の上に新しいページを置き、デザインごとのやり方で見せる。
@MainActor
public enum PageTurn {
    /// 前の切り替えが終わる前に次へ移った時に、片付けるもの
    private static var leftovers: [UIView] = []

    /// 今のページを写す。動かさない時は、写さない。
    public static func photograph(_ page: UIView) -> UIView? {
        guard Look.shared.moves, page.bounds.width > 0, page.window != nil else { return nil }
        switch Look.shared.design {
        case .note: return picture(of: page).map { UIImageView(image: $0) }
        default: return page.snapshotView(afterScreenUpdates: false)
        }
    }

    /// old は前のページの写真で、page の下に置いてある。終わったら外す。forward は、右のページへ進む時。
    public static func run(to page: UIView, over old: UIView, forward: Bool) {
        for view in leftovers { view.removeFromSuperview() }
        leftovers = [old]
        guard let place = page.superview else { return }
        switch Look.shared.design {
        case .board: wipe(page, old, forward: forward)
        case .note: turn(page, old, on: place, forward: forward)
        case .station:
            if let train = StationPass.run(page, old, on: place, forward: forward) { leftovers.append(train) } else { old.removeFromSuperview() }
        case .stars: leftovers.append(SkyTurn.run(page, old, on: place, forward: forward))
        case .tape: TapeFlip.run(page, old, on: place, forward: forward)
        case .ink: leftovers.append(InkTurn.run(page, old, on: place, forward: forward))
        default:
            page.alpha = 0
            UIView.animate(withDuration: 0.2) { page.alpha = 1 } completion: { _ in old.removeFromSuperview() }
        }
    }

    /// 地の色の上に写した 1 枚
    private static func picture(of page: UIView) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(page.traitCollection.displayScale, 2)
        format.opaque = true
        let color = Look.shared.palette.cg("page")
        return UIGraphicsImageRenderer(bounds: page.bounds, format: format).image { context in
            context.cgContext.setFillColor(color)
            context.fill(page.bounds)
            page.drawHierarchy(in: page.bounds, afterScreenUpdates: false)
        }
    }

    /// 進む時は前のページを左へめくり、戻る時は左から次のページをかぶせる
    private static func turn(_ page: UIView, _ old: UIView, on place: UIView, forward: Bool) {
        if forward {
            guard let image = (old as? UIImageView)?.image?.cgImage else { return old.removeFromSuperview() }
            old.removeFromSuperview()
            leftovers = [NoteTurn.run(image, on: place, isLeaving: true) {}]
            return
        }
        // 戻る時は、次のページを写せるように、前のページの下で一度描かせる
        place.bringSubviewToFront(old)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak page, weak place, weak old] in
            guard let page, let place, let old, page.superview === place, old.superview === place, let image = picture(of: page)?.cgImage else {
                old?.removeFromSuperview()
                return
            }
            leftovers = [old, NoteTurn.run(image, on: place, isLeaving: false) { old.removeFromSuperview() }]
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
        page.superview.map { dust(path, thick, on: $0, seconds, curve) }
    }

    /// 拭いたばかりの所に残る、粉の筋。すぐ消える。
    private static func dust(_ path: UIBezierPath, _ thick: CGFloat, on place: UIView, _ seconds: Double, _ curve: CAMediaTimingFunction) {
        let palette = Look.shared.palette, view = UIView(frame: place.bounds), trail = CAShapeLayer(), grain = CALayer()
        view.isUserInteractionEnabled = false
        trail.path = path.cgPath
        trail.fillColor = nil
        trail.strokeColor = palette.cg("dust").copy(alpha: 0.6)
        trail.lineWidth = thick * 0.94
        trail.lineCap = .round
        trail.lineJoin = .round
        grain.frame = view.bounds
        grain.contents = Tiles.image("smear")
        grain.contentsGravity = .resizeAspectFill
        view.layer.addSublayer(trail)
        view.layer.mask = grain
        place.addSubview(view)

        CATransaction.begin()
        CATransaction.setCompletionBlock { view.removeFromSuperview() }
        let wiping = CABasicAnimation(keyPath: "strokeEnd"), fading = CAKeyframeAnimation(keyPath: "opacity")
        wiping.fromValue = 0
        wiping.toValue = 1
        wiping.duration = seconds
        wiping.timingFunction = curve
        fading.values = [1, 1, 0]
        fading.keyTimes = [0, 0.42, 1]
        fading.duration = seconds * 2.3
        view.layer.opacity = 0
        trail.add(wiping, forKey: "wipe")
        view.layer.add(fading, forKey: "fade")
        CATransaction.commit()
    }
}
#endif
