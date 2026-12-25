import CoreGraphics
import CoreText
import Foundation
import SwiftUI

/// 絵を、動きを止めた 1 枚として描く。小さなアイコンは、これで画像にしておいて使い回す。
struct ArtPainter {
    var supplies: ArtSupplies

    /// 左上が (0, 0) の context に描く
    func draw(_ art: Art, in context: CGContext) {
        for node in art.nodes { draw(node, in: context) }
    }

    /// 動きが終わった時の値。ずっと続く動きなら、初めの値。
    private func rest(_ node: Art.Node, _ key: String) -> Art.Value? {
        guard let motion = node.a?[key] else { return nil }
        return motion.n == 0 || motion.alt == true ? motion.v.first : motion.v.last
    }

    private func value(_ node: Art.Node, _ key: String, _ base: Double) -> Double {
        if let binding = node.bind?[key] { return binding.value(0) }
        return rest(node, key)?.number ?? base
    }

    private func draw(_ node: Art.Node, in context: CGContext) {
        let opacity = value(node, "o", node.o ?? 1)
        guard opacity > 0.001 else { return }
        let x = value(node, "x", node.x ?? 0), y = value(node, "y", node.y ?? 0), turn = value(node, "r", node.r ?? 0)
        let s = value(node, "s", node.s ?? 1)
        let sx = value(node, "sx", node.sx ?? 1) * s, sy = value(node, "sy", node.sy ?? 1) * s
        let px = node.px ?? 0, py = node.py ?? 0
        context.saveGState()
        context.translateBy(x: x + px, y: y + py)
        context.rotate(by: turn * .pi / 180)
        context.scaleBy(x: sx, y: sy)
        context.translateBy(x: -px, y: -py)
        let isLayered = node.mask != nil || opacity < 0.999
        context.setAlpha(opacity)
        if isLayered { context.beginTransparencyLayer(auxiliaryInfo: nil) }
        content(node, in: context)
        if let mask = node.mask {
            context.saveGState()
            context.setBlendMode(.destinationIn)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.setBlendMode(.normal)
            draw(mask, in: context)
            context.endTransparencyLayer()
            context.restoreGState()
        }
        if isLayered { context.endTransparencyLayer() }
        context.restoreGState()
    }

    private func content(_ node: Art.Node, in context: CGContext) {
        if let clip = node.clip {
            context.addPath(ArtPath.path(clip))
            context.clip(using: node.eo == true ? .evenOdd : .winding)
        }
        if let text = rest(node, "d")?.text ?? node.d { shape(ArtPath.path(text), node, in: context) }
        if let text = node.t { shape(ArtLetters.path(text, node, font: supplies.font), node, in: context) }
        for child in node.c ?? [] { draw(child, in: context) }
    }

    private func shape(_ path: CGPath, _ node: Art.Node, in context: CGContext) {
        if let fill = node.f { paint(fill, over: path, isEvenOdd: node.eo == true, in: context) }
        guard let stroke = node.st else { return }
        let from = value(node, "d0", node.d0 ?? 0), to = value(node, "d1", node.d1 ?? 1)
        guard to > from else { return }
        let part: CGPath = from > 0 || to < 1 ? Path(path).trimmedPath(from: from, to: to).cgPath : path
        let cap: CGLineCap = node.cap == "b" ? .butt : node.cap == "s" ? .square : .round
        let join: CGLineJoin = node.join == "m" ? .miter : node.join == "b" ? .bevel : .round
        var line = part
        if let dash = node.dash { line = line.copy(dashingWithPhase: node.dp ?? 0, lengths: dash.map { CGFloat($0) }) }
        line = line.copy(strokingWithWidth: value(node, "w", node.w ?? 1), lineCap: cap, lineJoin: join, miterLimit: 10)
        paint(stroke, over: line, isEvenOdd: false, in: context)
    }

    private func paint(_ paint: Art.Paint, over path: CGPath, isEvenOdd: Bool, in context: CGContext) {
        let rule: CGPathFillRule = isEvenOdd ? .evenOdd : .winding
        let stops: [Art.Paint.Stop]
        switch paint {
        case .color(let name) where name == "cut" || supplies.isStencil && name.hasPrefix("on"):
            // 看板の絵のように、下に塗った形を切り抜く
            context.saveGState()
            context.setBlendMode(.destinationOut)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.addPath(path)
            context.fillPath(using: rule)
            return context.restoreGState()
        case .color(let name):
            context.setFillColor(supplies.paint(name))
            context.addPath(path)
            return context.fillPath(using: rule)
        case .tile(let name, let tint, let scale):
            guard let image = supplies.tile(name, supplies.paint(tint)) else { return }
            context.saveGState()
            context.addPath(path)
            context.clip(using: rule)
            context.draw(image, in: CGRect(x: 0, y: 0, width: Double(image.width) * scale, height: Double(image.height) * scale), byTiling: true)
            return context.restoreGState()
        case .linear(_, let list), .radial(_, let list): stops = list
        }
        let colors = stops.map { supplies.paint($0.color) } as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: stops.map { CGFloat($0.at) }) else { return }
        let whole: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        context.saveGState()
        context.addPath(path)
        context.clip(using: rule)
        if case .linear(let p, _) = paint {
            context.drawLinearGradient(gradient, start: CGPoint(x: p[0], y: p[1]), end: CGPoint(x: p[2], y: p[3]), options: whole)
        } else if case .radial(let p, _) = paint {
            let center = CGPoint(x: p[0], y: p[1])
            context.drawRadialGradient(gradient, startCenter: center, startRadius: p.count > 3 ? p[3] : 0, endCenter: center, endRadius: p[2], options: whole)
        }
        context.restoreGState()
    }
}

/// 字を形にする
enum ArtLetters {
    static func path(_ text: String, _ node: Art.Node, font make: (String, Double) -> CTFont) -> CGPath {
        let font = make(node.font ?? "", node.size ?? 16)
        var attributes: [CFString: Any] = [kCTFontAttributeName: font]
        if let space = node.sp { attributes[kCTKernAttributeName] = space }
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let left: Double = node.al == "l" ? 0 : node.al == "r" ? -width : -width / 2
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run), used = CTRunGetAttributes(run) as NSDictionary
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &places)
            // 字体にない字は、CoreText が別の字体に替えている
            guard let value = used[kCTFontAttributeName] else { continue }
            let runFont = value as! CTFont
            for index in 0..<count {
                let move = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: left + places[index].x, ty: -places[index].y)
                if let glyph = CTFontCreatePathForGlyph(runFont, glyphs[index], nil) { path.addPath(glyph, transform: move) }
            }
        }
        return path
    }
}
