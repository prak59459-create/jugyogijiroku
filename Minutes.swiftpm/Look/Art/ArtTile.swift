import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// 濃さだけの画像に色を付けて、並べて塗る色にする
enum ArtTile {
    static func color(_ image: CGImage, tint: CGColor, scale: Double) -> CGColor? {
        let size = CGSize(width: image.width, height: image.height)
        let rect = CGRect(origin: .zero, size: size)
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: rect)
        context.setBlendMode(.sourceIn)
        context.setFillColor(tint)
        context.fill(rect)
        guard let tinted = context.makeImage() else { return nil }
        #if canImport(UIKit)
        return UIColor(patternImage: UIImage(cgImage: tinted, scale: 1 / scale, orientation: .up)).cgColor
        #else
        return NSColor(patternImage: NSImage(cgImage: tinted, size: CGSize(width: size.width * scale, height: size.height * scale))).cgColor
        #endif
    }
}
