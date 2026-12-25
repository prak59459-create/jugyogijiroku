import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import MinutesLook
#if os(macOS)
import AppKit
#endif

/// design フォルダの模様と、デザインの色で絵を描く
struct ArtRoom {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../..").standardizedFileURL
    private static let tiles = root.appending(path: "Minutes.swiftpm/Sources/Assets.xcassets")

    static func image(_ name: String) -> CGImage? {
        let file = tiles.appending(path: "\(name).imageset/\(name).png")
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func supplies(_ design: String, _ tone: String) -> ArtSupplies {
        let colors = ArtBook.colors(design)[tone] ?? [:]
        return ArtSupplies(
            color: { name in
                if name.hasPrefix("#") { return ArtBook.color(hex: name) }
                guard let hex = colors[name] else {
                    Issue.record("色がない: \(design) \(name)")
                    return CGColor(gray: 0, alpha: 1)
                }
                return ArtBook.color(hex: hex)
            },
            tile: { name, tint in image(name).flatMap { ArtTile.tinted($0, tint) } },
            font: { name, size in CTFontCreateWithName((name.isEmpty ? "HiraginoSans-W6" : name) as CFString, size, nil) })
    }

    static func write(_ image: CGImage, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["ART_OUT"] else { return }
        let file = URL(filePath: folder).appending(path: "\(name).png")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, image, nil)
        #expect(CGImageDestinationFinalize(target))
    }
}

@Suite struct ArtTests {
    static let designs = ArtBook.all.keys.sorted()

    /// 画面が名前で選ぶ色
    private static let names: Set<String> = [
        "page", "card", "rule", "margin", "ink", "faint", "pen", "supplement", "accent", "onAccent", "record", "onRecord", "paperAccent",
        "red", "blue", "green", "orange", "purple", "teal", "brown", "pink", "indigo", "mint", "yellow", "important", "exam", "homework", "unclear",
    ]

    /// 画面に使う色がそろっていて、字が読める濃さになっている
    @Test(arguments: designs) func colorsAreReadable(_ design: String) throws {
        for (tone, colors) in ArtBook.colors(design) {
            #expect(ArtTests.names.subtracting(colors.keys) == [], "\(design) \(tone)")
            func contrast(_ front: String, _ back: String) throws -> Double {
                let a = ArtTests.light(try #require(colors[front])), b = ArtTests.light(try #require(colors[back]))
                return (max(a, b) + 0.05) / (min(a, b) + 0.05)
            }
            for back in ["page", "card"] {
                #expect(try contrast("ink", back) >= 7, "\(design) \(tone) ink \(back)")
                for front in ["faint", "accent", "pen", "record"] { #expect(try contrast(front, back) >= 4.5, "\(design) \(tone) \(front) \(back)") }
            }
            #expect(try contrast("onAccent", "accent") >= 4.5, "\(design) \(tone) onAccent")
            #expect(try contrast("onRecord", "record") >= 4.5, "\(design) \(tone) onRecord")
        }
    }

    /// 明るさ（WCAG の相対輝度）
    private static func light(_ hex: String) -> Double {
        let parts = ArtBook.color(hex: hex).components ?? [0, 0, 0]
        let linear = parts.prefix(3).map { value -> Double in value <= 0.04045 ? Double(value) / 12.92 : pow((Double(value) + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    /// どの絵も読めて、使っている色と模様がそろっている
    @Test(arguments: designs) func drawsEveryScene(_ design: String) throws {
        let colors = ArtBook.colors(design)
        #expect(Set(colors["day"]?.keys ?? [:].keys) == Set(colors["night"]?.keys ?? [:].keys) && colors.count == 2)
        for tone in ["day", "night"] {
            let painter = ArtPainter(supplies: ArtRoom.supplies(design, tone))
            for name in try #require(ArtBook.all[design]).scenes.keys.sorted() {
                let art = try #require(try ArtBook.art(design, name)), scale = 2.0
                let width = Int(art.size[0] * scale), height = Int(art.size[1] * scale)
                let context = try #require(CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.translateBy(x: 0, y: CGFloat(height))
                context.scaleBy(x: scale, y: -scale)
                painter.draw(art, in: context)
                try ArtRoom.write(#require(context.makeImage()), "\(design)/\(tone)/\(name)")
            }
        }
    }
}

#if os(macOS)
import Metal
import QuartzCore

/// 動きを、画面と同じ描き方で、決まった時刻の 1 枚にする。ART_SHOTS に「board:opening:0.5,1」のように書いたものだけ。
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["ART_SHOTS"] != nil))
struct ArtMotionTests {
    @Test @MainActor func drawsMotions() throws {
        let shots = ProcessInfo.processInfo.environment["ART_SHOTS"] ?? ""
        // GPU のない Mac では描けない
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let queue = try #require(device.makeCommandQueue())
        for shot in shots.split(separator: " ") {
            let parts = shot.split(separator: ":").map(String.init), design = parts[0], name = parts[1]
            let art = try #require(try ArtBook.art(design, name)), supplies = ArtRoom.supplies(design, "day")
            let times = parts[2].split(separator: ",").compactMap { Double($0) }, scale = parts.count > 3 ? Double(parts[3]) ?? 1 : 1
            let width = Int(art.size[0] * scale), height = Int(art.size[1] * scale)
            for time in times {
                let stage = ArtStage(art, supplies: supplies), holder = CALayer()
                holder.bounds = CGRect(x: 0, y: 0, width: width, height: height)
                holder.anchorPoint = .zero
                holder.backgroundColor = supplies.paint("page")
                stage.root.transform = CATransform3DMakeScale(scale, scale, 1)
                holder.addSublayer(stage.root)
                stage.seek(to: time)
                let layout = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
                layout.usage = [.renderTarget, .shaderRead]
                layout.storageMode = .shared
                let texture = try #require(device.makeTexture(descriptor: layout))
                let renderer = CARenderer(mtlTexture: texture, options: [
                    kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, kCARendererMetalCommandQueue: queue,
                ])
                renderer.layer = holder
                renderer.bounds = holder.bounds
                CATransaction.flush()
                renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
                renderer.addUpdate(renderer.bounds)
                renderer.render()
                renderer.endFrame()
                let done = try #require(queue.makeCommandBuffer())
                done.commit()
                done.waitUntilCompleted()
                var bytes = [UInt8](repeating: 0, count: width * height * 4)
                texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
                let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                let image = try #require(CGImage(
                    width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
                try ArtRoom.write(image, "motion/\(design)-\(name)-\(time)")
            }
        }
    }
}
#endif
