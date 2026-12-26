import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 並べても継ぎ目が出ない模様。黒に、濃さだけが付いている。
@MainActor
public enum Tiles {
    /// 試験では、模様のファイルを置いた所から読む
    static var folder: URL?
    private static var images: [String: CGImage] = [:]

    public static func image(_ name: String) -> CGImage? {
        if let image = images[name] { return image }
        let image = load(name)
        images[name] = image
        return image
    }

    private static func load(_ name: String) -> CGImage? {
        if let folder {
            guard let source = CGImageSourceCreateWithURL(folder.appending(path: "\(name).imageset/\(name).png") as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        #if canImport(UIKit)
        return UIImage(named: name)?.cgImage
        #else
        return nil
        #endif
    }
}

/// 模様を敷きつめる。tint がなければ、切り抜きに使う。
public struct Grain: View {
    var name: String
    var tint: String?
    /// 1 ピクセルの大きさ（pt）
    var scale: CGFloat

    public init(name: String, tint: String? = nil, scale: CGFloat = 0.5) {
        self.name = name
        self.tint = tint
        self.scale = scale
    }

    public var body: some View {
        let color: CGColor? = tint.map { Look.shared.palette.cg($0) }
        if let image = ArtShelf.tile(name, color) {
            Image(decorative: image, scale: 1 / scale).resizable(resizingMode: .tile)
        } else {
            Color.black
        }
    }

    /// 形を、模様で塗る時に使う
    public static func paint(_ name: String, _ tint: String, scale: CGFloat = 0.5) -> ImagePaint? {
        ArtShelf.tile(name, Look.shared.palette.cg(tint)).map { ImagePaint(image: Image(decorative: $0, scale: 1 / scale)) }
    }
}

/// 絵を、すき間なく敷きつめる
public struct ArtTiling: View {
    var name: String

    public init(name: String) {
        self.name = name
    }

    public var body: some View {
        if let image = ArtShelf.image(name, Look.shared.palette, scale: 2) {
            Image(decorative: image, scale: 2).resizable(resizingMode: .tile)
        }
    }
}
