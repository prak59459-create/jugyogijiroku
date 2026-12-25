#if canImport(UIKit)
import SwiftUI
import UIKit

/// ノートのページをめくる。ページの写真を縦の短冊に分け、外側から順に曲げて裏返す。形は design/mock/turn.html で決めた。
@MainActor
public enum NoteTurn {
    private static let count = 14
    private static let seconds = 0.74
    /// 0 から 1 までの、形を決めておく時刻
    private static let times: [Double] = (0...18).map { Double($0) / 18 }

    /// index 番目の短冊の傾き。外側ほど先に動く。
    private static func angle(_ index: Int, _ time: Double) -> Double {
        let lag = 0.26 * (1 - Double(min(max(index, 0), count - 1)) / Double(count - 1))
        let x = min(max((time * 0.6 - lag) / 0.74, 0), 1)
        return -172 * x * x * (3 - 2 * x) * .pi / 180
    }

    /// 短冊の境目の、影の濃さ
    private static func shade(_ index: Int, _ time: Double, isBack: Bool) -> Double {
        func dark(_ index: Int) -> Double {
            let tilt = abs(sin(angle(index, time)))
            return isBack ? 0.15 * tilt + 0.02 : 0.36 * pow(tilt, 1.5)
        }
        return (dark(index) + dark(index + 1)) / 2
    }

    /// picture を view の上でめくる。isLeaving なら左へめくって消え、そうでなければ左から戻ってきて重なる。
    public static func run(_ picture: CGImage, on view: UIView, isLeaving: Bool, completion: @escaping () -> Void) -> UIView {
        let stage = UIView(frame: view.bounds)
        stage.isUserInteractionEnabled = false
        stage.clipsToBounds = true
        view.addSubview(stage)
        let size = view.bounds.size, times: [Double] = isLeaving ? NoteTurn.times : NoteTurn.times.reversed()

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            stage.removeFromSuperview()
            completion()
        }
        stage.layer.addSublayer(shadow(size, times))
        let room = CALayer()
        room.bounds = stage.bounds
        room.anchorPoint = CGPoint(x: 0.42, y: 0.5)
        room.position = CGPoint(x: size.width * 0.42, y: size.height / 2)
        room.sublayerTransform.m34 = -1 / 2000
        stage.layer.addSublayer(room)

        let width = size.width / CGFloat(count)
        var parent: CALayer = room
        for index in 0..<count {
            let joint = CATransformLayer()
            joint.bounds = CGRect(x: 0, y: 0, width: width, height: size.height)
            joint.anchorPoint = CGPoint(x: 0, y: 0.5)
            joint.position = CGPoint(x: index == 0 ? 0 : width, y: size.height / 2)
            for isBack in [false, true] { joint.addSublayer(face(picture, index, size, times, isBack: isBack)) }
            let turns: [Double] = times.map { angle(index, $0) - (index == 0 ? 0 : angle(index - 1, $0)) }
            let bend = keyframes("transform.rotation.y", turns.map { NSNumber(value: $0) })
            bend.calculationMode = .cubic
            joint.add(bend, forKey: "bend")
            parent.addSublayer(joint)
            parent = joint
        }
        CATransaction.commit()
        return stage
    }

    /// 短冊の表か裏。裏には、表の字がうすく透ける。
    private static func face(_ picture: CGImage, _ index: Int, _ size: CGSize, _ times: [Double], isBack: Bool) -> CALayer {
        // 継ぎ目が見えないように、隣へ 1 だけ重ねる
        let width = size.width / CGFloat(count), frame = CGRect(x: 0, y: 0, width: width + 1, height: size.height)
        let slice = CGRect(x: CGFloat(index) / CGFloat(count), y: 0, width: frame.width / size.width, height: 1)
        let face = CALayer(), print = isBack ? CALayer() : face, dark = CAGradientLayer()
        face.frame = frame
        print.contents = picture
        print.contentsRect = slice
        if isBack {
            face.backgroundColor = Look.shared.palette.cg("page")
            print.frame = frame
            print.opacity = 0.09
            print.transform = CATransform3DMakeScale(-1, 1, 1)
            face.addSublayer(print)
        }
        dark.frame = frame
        dark.startPoint = CGPoint(x: 0, y: 0.5)
        dark.endPoint = CGPoint(x: 1, y: 0.5)
        let ink = isBack ? CGColor(srgbRed: 0.24, green: 0.19, blue: 0.12, alpha: 1) : CGColor(srgbRed: 0.09, green: 0.08, blue: 0.16, alpha: 1)
        func colors(_ time: Double) -> [CGColor] {
            let near = shade(index - 1, time, isBack: isBack), far = shade(index, time, isBack: isBack)
            let ends: [CGFloat] = isBack ? [CGFloat(far), CGFloat(near)] : [CGFloat(near), CGFloat(far)]
            return ends.map { ink.copy(alpha: $0) ?? ink }
        }
        dark.colors = colors(times[0])
        dark.add(keyframes("colors", times.map { colors($0) }), forKey: "shade")
        face.addSublayer(dark)
        for layer in [face, print, dark] { layer.isDoubleSided = false }
        if isBack { face.transform = CATransform3DMakeRotation(.pi, 0, 1, 0) }
        return face
    }

    /// 下のページに落ちる影
    private static func shadow(_ size: CGSize, _ times: [Double]) -> CALayer {
        let layer = CAGradientLayer(), ink = CGColor(srgbRed: 0.09, green: 0.08, blue: 0.16, alpha: 1)
        layer.frame = CGRect(origin: .zero, size: size)
        layer.startPoint = CGPoint(x: 0, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 0.5)
        func reach(_ time: Double) -> Double { max((0..<count).reduce(0) { $0 + cos(angle($1, time)) } / Double(count), 0) }
        func colors(_ time: Double) -> [CGColor] {
            let rest = 1 - time * 0.6
            let depths: [CGFloat] = time >= 1 ? [0, 0, 0] : [CGFloat(0.4 * rest), CGFloat(0.3 * pow(rest, 0.7)), 0]
            return depths.map { ink.copy(alpha: $0) ?? ink }
        }
        func places(_ time: Double) -> [NSNumber] {
            let here = reach(time)
            let marks: [Double] = [0, here, here + (40 + 260 * (1 - time * 0.6)) / Double(size.width)]
            return marks.map { NSNumber(value: $0) }
        }
        layer.colors = colors(times[0])
        layer.locations = places(times[0])
        layer.add(keyframes("colors", times.map { colors($0) }), forKey: "colors")
        layer.add(keyframes("locations", times.map { places($0) }), forKey: "locations")
        return layer
    }

    private static func keyframes(_ path: String, _ values: [Any]) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: path)
        animation.values = values
        animation.duration = seconds
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        return animation
    }
}
#endif
