import CoreGraphics
import Foundation

/// 濃さだけの画像（チョークの粉、紙の目など）に色を付けて、敷きつめる
enum ArtTile {
    /// 1 枚の大きさ（ピクセル）。画面の端から端まで届く。
    private static let side = 2048

    static func tinted(_ image: CGImage, _ color: CGColor) -> CGImage? {
        sheet(width: image.width, height: image.height) { context, all in
            context.draw(image, in: all)
            context.setBlendMode(.sourceIn)
            context.setFillColor(color)
            context.fill(all)
        }
    }

    /// 敷きつめた 1 枚。同じものは作り直さない。
    @MainActor
    static func wall(_ name: String, _ tint: String, _ supplies: ArtSupplies) -> CGImage? {
        let color = supplies.paint(tint), key = "\(name) \(color.components ?? [])"
        if let wall = walls[key] { return wall }
        guard let tile = supplies.tile(name, color) else { return nil }
        let wall = sheet(width: side, height: side) { context, _ in
            context.draw(tile, in: CGRect(x: 0, y: 0, width: tile.width, height: tile.height), byTiling: true)
        }
        walls[key] = wall
        return wall
    }

    /// デザインを替えた時に捨てる
    @MainActor static func forget() { walls = [:] }
    @MainActor private static var walls: [String: CGImage] = [:]

    private static func sheet(width: Int, height: Int, _ draw: (CGContext, CGRect) -> Void) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        draw(context, CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
