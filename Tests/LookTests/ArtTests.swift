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

/// 動く絵を、画面と同じ描き方で画像にする。GPU のない Mac では作れない。
@MainActor
struct ArtCamera {
    private let device: any MTLDevice
    private let queue: any MTLCommandQueue

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        // 仮想の GPU では、真っ黒な絵しかできない
        let probe = CALayer()
        probe.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        probe.anchorPoint = .zero
        probe.backgroundColor = CGColor(gray: 1, alpha: 1)
        guard let picture = try? develop(probe, 16, 16), let bytes = picture.dataProvider?.data as Data?, bytes[bytes.count / 2] > 200 else { return nil }
    }

    func shoot(_ art: Art, _ supplies: ArtSupplies, at time: Double, scale: Double) throws -> CGImage {
        let width = Int(art.size[0] * scale), height = Int(art.size[1] * scale)
        let stage = ArtStage(art, supplies: supplies), holder = CALayer()
        holder.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        holder.anchorPoint = .zero
        holder.backgroundColor = supplies.paint("page")
        stage.root.transform = CATransform3DMakeScale(scale, scale, 1)
        holder.addSublayer(stage.root)
        stage.seek(to: time)
        return try develop(holder, width, height)
    }

    private func develop(_ holder: CALayer, _ width: Int, _ height: Int) throws -> CGImage {
        let layout = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        layout.usage = [.renderTarget, .shaderRead]
        layout.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: layout)), space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: space, kCARendererMetalCommandQueue: queue])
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
        return try #require(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
            bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }
}

/// 動く絵の試し見と、止まった絵との見くらべ
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["ART_SHOTS"] != nil))
struct ArtMotionTests {
    /// ART_SHOTS に「board:opening:0.5,1」のように書いたものを、決まった時刻の 1 枚にする
    @Test @MainActor func drawsMotions() throws {
        guard let camera = ArtCamera() else { return }
        let shots = ProcessInfo.processInfo.environment["ART_SHOTS"] ?? ""
        for shot in shots.split(separator: " ") {
            let parts = shot.split(separator: ":").map(String.init), design = parts[0], name = parts[1]
            let art = try #require(try ArtBook.art(design, name)), supplies = ArtRoom.supplies(design, "day")
            let scale = parts.count > 3 ? Double(parts[3]) ?? 1 : 1
            for time in parts[2].split(separator: ",").compactMap({ Double($0) }) {
                try ArtRoom.write(camera.shoot(art, supplies, at: time, scale: scale), "motion/\(design)-\(name)-\(time)")
            }
        }
    }

    /// 動きを外した絵は、止まった絵と同じに見える
    @Test(arguments: ArtTests.designs) @MainActor func matchesStillPictures(_ design: String) throws {
        guard let camera = ArtCamera() else { return }
        let supplies = ArtRoom.supplies(design, "day"), painter = ArtPainter(supplies: supplies)
        // 切り抜きのある絵は、動かさずに見せる
        for (name, text) in try #require(ArtBook.all[design]).scenes.sorted(by: { $0.key < $1.key }) where !text.contains("\"cut\"") {
            let art = try ArtMotionTests.frozen(text), space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let moving = try camera.shoot(art, supplies, at: 0, scale: 1)
            let context = try #require(CGContext(
                data: nil, width: moving.width, height: moving.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(supplies.paint("page"))
            context.fill(CGRect(x: 0, y: 0, width: moving.width, height: moving.height))
            context.translateBy(x: 0, y: CGFloat(moving.height))
            context.scaleBy(x: 1, y: -1)
            painter.draw(art, in: context)
            let still = try #require(context.makeImage()), gap = try ArtMotionTests.gap(moving, still)
            // 模様のある絵は、模様の始まる場所が少しずれるので、ゆるく見る
            guard gap > (text.contains("\"tile\"") ? 0.1 : 0.05) else { continue }
            Issue.record("動く絵がちがう: \(design) \(name) \(gap)")
            try ArtRoom.write(moving, "gap/\(design)-\(name)-moving")
            try ArtRoom.write(still, "gap/\(design)-\(name)-still")
        }
    }

    /// 動きを外して、動かない時の値にした絵
    private static func frozen(_ text: String) throws -> Art {
        func rest(_ node: [String: Any]) -> [String: Any] {
            var node = node
            for (key, value) in node["a"] as? [String: [String: Any]] ?? [:] {
                let values = value["v"] as? [Any] ?? [], goesOn = value["n"] as? Double == 0 || value["alt"] as? Bool == true
                if let last = goesOn ? values.first : values.last { node[key] = last }
            }
            for (key, value) in node["bind"] as? [String: [Any]] ?? [:] { node[key] = value[1] }
            node["a"] = nil
            node["bind"] = nil
            if let inner = node["c"] as? [[String: Any]] { node["c"] = inner.map(rest) }
            if let mask = node["mask"] as? [String: Any] { node["mask"] = rest(mask) }
            return node
        }
        var art = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        art["nodes"] = (art["nodes"] as? [[String: Any]] ?? []).map(rest)
        return try JSONDecoder().decode(Art.self, from: JSONSerialization.data(withJSONObject: art))
    }

    /// 2 枚のちがい。模様の細かいずれを見ないように、小さくしてからくらべる。0 は同じ、1 は白と黒。
    private static func gap(_ one: CGImage, _ other: CGImage) throws -> Double {
        let width = max(one.width / 8, 6), height = max(one.height / 8, 6)
        func small(_ image: CGImage) throws -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            try bytes.withUnsafeMutableBytes { buffer in
                let context = try #require(CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            return bytes
        }
        let a = try small(one), b = try small(other)
        // いちばんちがう所の近くを見る。小さな部品が消えていても気づけるように、全体の平均にはしない。
        let gaps = stride(from: 0, to: a.count, by: 4).map { at -> Double in
            let parts: [Int] = (0..<3).map { abs(Int(a[at + $0]) - Int(b[at + $0])) }
            return Double(parts.max() ?? 0) / 255
        }
        let worst = gaps.sorted(by: >).prefix(max(gaps.count / 50, 3))
        return worst.reduce(0, +) / Double(worst.count)
    }
}
#endif
