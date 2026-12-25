#if canImport(UIKit)
import SwiftUI
import UIKit

/// ページの切り替え。目の前を電車が通りすぎると、次のページになっている。
@MainActor
public enum StationPass {
    private static let seconds = 0.84
    /// 電車の絵の大きさ。前と次のページの境目は、いつも電車のまん中の後ろに隠れる。
    private static let art = CGSize(width: 1580, height: 520)

    /// old の上に置いた page を、電車が通った所から見せる。電車の絵がなければ nil。
    public static func run(_ page: UIView, _ old: UIView, on place: UIView, forward: Bool) -> UIView? {
        guard let picture = ArtShelf.image("express", Look.shared.palette, scale: 1.5) else { return nil }
        let size = place.bounds.size, zoom = size.height * 1.09 / art.height, width = art.width * zoom, height = art.height * zoom
        let train = UIView(frame: CGRect(x: size.width * 2 + width, y: size.height * -0.07, width: width, height: height))
        train.isUserInteractionEnabled = false
        train.layer.contents = picture
        // 絵は左へ走る向き。戻る時は、裏返して右へ走らせる。
        if !forward { train.transform = CGAffineTransform(scaleX: -1, y: 1) }
        place.addSubview(train)

        let mask = CALayer()
        mask.backgroundColor = UIColor.black.cgColor
        mask.anchorPoint = CGPoint(x: forward ? 0 : 1, y: 0)
        mask.bounds = CGRect(x: 0, y: 0, width: size.width + width, height: size.height)
        page.layer.mask = mask

        let start: CGFloat = forward ? size.width + width / 2 : -width / 2, end: CGFloat = forward ? -width / 2 : size.width + width / 2
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            page.layer.mask = nil
            train.removeFromSuperview()
            old.removeFromSuperview()
        }
        for part in [train.layer, mask] {
            let run = CABasicAnimation(keyPath: "position.x")
            run.fromValue = start
            run.toValue = end
            run.duration = seconds
            run.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.22, 0.72, 0.82)
            run.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            part.add(run, forKey: "run")
        }
        mask.position = CGPoint(x: end, y: 0)
        CATransaction.commit()
        return train
    }
}
#endif
