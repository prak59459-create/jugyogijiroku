#if canImport(UIKit)
import SwiftUI
import UIKit

/// ページの切り替え。カセットを裏返すように、画面を 1 枚の板として回す。
@MainActor
public enum TapeFlip {
    private static let seconds = 0.66

    /// old の上に置いた page を、裏側から回して見せる
    public static func run(_ page: UIView, _ old: UIView, on place: UIView, forward: Bool) {
        let size = place.bounds.size, before = (contents: place.layer.contents, gravity: place.layer.contentsGravity, lens: place.layer.sublayerTransform, clips: place.clipsToBounds)
        // 回っている間、後ろに見える地
        place.layer.contents = ArtShelf.image("flip", Look.shared.palette, scale: 1.5)
        place.layer.contentsGravity = .resizeAspectFill
        place.clipsToBounds = true
        var lens = CATransform3DIdentity
        lens.m34 = -1 / (size.width * 1.7)
        place.layer.sublayerTransform = lens
        for part in [page.layer, old.layer] {
            part.isDoubleSided = false
            part.cornerRadius = 26
            part.masksToBounds = true
        }

        let way: Double = forward ? -1 : 1
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            old.removeFromSuperview()
            // 次の切り替えが始まっていたら、そちらに任せる
            guard page.layer.animation(forKey: "flip") == nil else { return }
            page.layer.isDoubleSided = true
            page.layer.cornerRadius = 0
            page.layer.masksToBounds = false
            place.layer.contents = before.contents
            place.layer.contentsGravity = before.gravity
            place.layer.sublayerTransform = before.lens
            place.clipsToBounds = before.clips
        }
        flip(old.layer, from: 0, to: way * .pi)
        flip(page.layer, from: -way * .pi, to: 0)
        old.layer.transform = CATransform3DMakeRotation(CGFloat(way * .pi), 0, 1, 0)
        CATransaction.commit()
    }

    private static func flip(_ layer: CALayer, from: Double, to: Double) {
        let steps = 44, turn = CAKeyframeAnimation(keyPath: "transform"), dim = CAKeyframeAnimation(keyPath: "opacity")
        var moves: [NSValue] = [], lights: [Double] = []
        for step in 0...steps {
            let time = Double(step) / Double(steps), angle = from + (to - from) * ease(time), far = 1 - 0.2 * sin(.pi * time)
            moves.append(NSValue(caTransform3D: CATransform3DConcat(CATransform3DMakeRotation(CGFloat(angle), 0, 1, 0), CATransform3DMakeScale(CGFloat(far), CGFloat(far), 1))))
            // ななめになるほど、暗くなる
            lights.append(0.45 + 0.55 * abs(cos(angle)))
        }
        turn.values = moves
        dim.values = lights
        for move in [turn, dim] {
            move.duration = seconds
            move.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        layer.add(turn, forKey: "flip")
        layer.add(dim, forKey: "dim")
    }

    /// ぱたんと回り、行きすぎて少しもどる
    private static func ease(_ time: Double) -> Double {
        let smooth = time < 0.5 ? 4 * time * time * time : 1 - pow(-2 * time + 2, 3) / 2
        return smooth + 0.035 * sin(.pi * min(max((time - 0.62) / 0.38, 0), 1)) * (time > 0.62 ? 1 : 0)
    }
}
#endif
