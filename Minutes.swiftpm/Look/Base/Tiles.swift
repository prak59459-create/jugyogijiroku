import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 並べても継ぎ目が出ない模様。黒に、濃さだけが付いている。
@MainActor
enum Tiles {
    /// 試験では、模様のファイルを置いた所から読む
    static var folder: URL?
    private static var images: [String: CGImage] = [:]

    static func image(_ name: String) -> CGImage? {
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
struct Grain: View {
    var name: String
    var tint: String?
    /// 1 ピクセルの大きさ（pt）
    var scale: CGFloat = 0.5

    var body: some View {
        let color: CGColor? = tint.map { Look.shared.palette.cg($0) }
        if let image = ArtShelf.tile(name, color) {
            Image(decorative: image, scale: 1 / scale).resizable(resizingMode: .tile)
        } else {
            Color.black
        }
    }
}
