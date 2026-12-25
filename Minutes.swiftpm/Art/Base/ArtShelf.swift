import CoreGraphics
import Foundation
import SwiftUI

/// 描いた絵を画像にして、使い回す
@MainActor
public enum ArtShelf {
    private static var images: [String: CGImage] = [:]
    private static var tiles: [String: CGImage] = [:]
    private static var arts: [String: Art] = [:]

    /// デザインや字体が変わった時に捨てる
    static func forget() {
        images = [:]
        tiles = [:]
    }

    static func art(_ name: String, _ design: Design) -> Art? {
        let key = "\(design.rawValue)/\(name)"
        if let art = arts[key] { return art }
        let art = try? ArtBook.art(design.rawValue, name)
        arts[key] = art
        return art
    }

    /// 動きのない 1 枚。scale は、絵の 1 が何ピクセルになるか。isStencil は、1 色で塗る時の型紙。
    public static func image(_ name: String, _ palette: Palette, scale: Double, isStencil: Bool = false) -> CGImage? {
        let key = "\(palette.design.rawValue)/\(palette.isNight)/\(name)/\(scale)/\(isStencil)"
        if let image = images[key] { return image }
        guard let art = art(name, palette.design) else { return nil }
        let width = Int((art.size[0] * scale).rounded(.up)), height = Int((art.size[1] * scale).rounded(.up))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        var supplies = Look.supplies(palette.design, palette)
        if isStencil {
            supplies.color = ArtShelf.stencil
            supplies.isStencil = true
        }
        ArtPainter(supplies: supplies).draw(art, in: context)
        let image = context.makeImage()
        images[key] = image
        return image
    }

    /// 敷きつめる 1 枚。今のデザインの絵を、横が across ピクセルになる大きさで描く。
    public static func image(_ name: String, across: Double) -> CGImage? {
        let look = Look.shared
        return art(name, look.design).flatMap { image(name, look.palette, scale: across / $0.size[0]) }
    }

    /// 線は濃く、マーカーは薄く、紙は抜く。カセットの 3 本のしまは、下へ行くほど薄くする。
    private static func stencil(_ name: String) -> CGColor {
        let bands: [String: CGFloat] = ["hlA": 0.76, "hlB": 0.54, "hlC": 0.34, "card": 0, "page": 0]
        return CGColor(gray: 0, alpha: bands[name] ?? (name.hasPrefix("hl") ? 0.26 : 1))
    }

    public static func tile(_ name: String, _ tint: CGColor?) -> CGImage? {
        guard let tint else { return Tiles.image(name) }
        let key = "\(name) \(tint.components ?? [])"
        if let tile = tiles[key] { return tile }
        let tile = Tiles.image(name).flatMap { ArtTile.tinted($0, tint) }
        tiles[key] = tile
        return tile
    }
}

/// 手で描いた絵を、止まったままで見せる
public struct ArtImage: View {
    var name: String
    var design: Design?
    var isNight: Bool?
    var isStencil = false

    public init(_ name: String, of design: Design? = nil, isNight: Bool? = nil) {
        self.name = name
        self.design = design
        self.isNight = isNight
    }

    /// 1 色で塗る時の型紙
    public init(stencil name: String) {
        self.name = name
        isStencil = true
    }

    public var body: some View {
        let look = Look.shared
        let palette = design == nil && isNight == nil ? look.palette : Palette.of(design ?? look.design, isNight: isNight ?? look.isNight)
        if let art = ArtShelf.art(name, palette.design), let image = ArtShelf.image(name, palette, scale: ArtImage.scale(art), isStencil: isStencil) {
            Image(decorative: image, scale: 1).resizable().interpolation(.high).aspectRatio(art.size[0] / art.size[1], contentMode: .fit)
        }
    }

    /// 小さい絵は細かく、大きい絵はふつうに描く
    private static func scale(_ art: Art) -> Double {
        let longest = max(art.size[0], art.size[1])
        return longest <= 60 ? 3 : longest <= 120 ? 2.5 : 2
    }
}
