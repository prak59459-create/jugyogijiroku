import CoreGraphics
import Foundation

/// SVG の path と同じ書き方の形を読む
enum ArtPath {
    static func path(_ text: String) -> CGPath {
        let path = CGMutablePath()
        var reader = Reader(bytes: Array(text.utf8))
        var start = CGPoint.zero, now = CGPoint.zero
        /// 前の曲線の、終わりの側の点。S と T で使う。
        var handle: CGPoint?
        var command: UInt8 = 0
        while let next = reader.command(after: command) {
            command = next
            let isRelative = command >= Letter.small, base: CGPoint = isRelative ? now : .zero
            func point() -> CGPoint {
                let x = reader.number(), y = reader.number()
                return CGPoint(x: base.x + x, y: base.y + y)
            }
            let previous = handle
            handle = nil
            switch command & 0xDF {
            case Letter.m:
                now = point()
                start = now
                path.move(to: now)
                command = isRelative ? Letter.smallL : Letter.l
            case Letter.l:
                now = point()
                path.addLine(to: now)
            case Letter.h:
                now.x = base.x + reader.number()
                path.addLine(to: now)
            case Letter.v:
                now.y = base.y + reader.number()
                path.addLine(to: now)
            case Letter.c:
                let first = point(), second = point(), end = point()
                path.addCurve(to: end, control1: first, control2: second)
                (now, handle) = (end, second)
            case Letter.s:
                let first: CGPoint = previous.map { CGPoint(x: 2 * now.x - $0.x, y: 2 * now.y - $0.y) } ?? now
                let second = point(), end = point()
                path.addCurve(to: end, control1: first, control2: second)
                (now, handle) = (end, second)
            case Letter.q:
                let middle = point(), end = point()
                path.addQuadCurve(to: end, control: middle)
                (now, handle) = (end, middle)
            case Letter.t:
                let middle: CGPoint = previous.map { CGPoint(x: 2 * now.x - $0.x, y: 2 * now.y - $0.y) } ?? now
                let end = point()
                path.addQuadCurve(to: end, control: middle)
                (now, handle) = (end, middle)
            case Letter.a:
                let rx = reader.number(), ry = reader.number(), turn = reader.number()
                let isLarge = reader.flag(), sweeps = reader.flag(), end = point()
                arc(path, from: now, to: end, rx: abs(rx), ry: abs(ry), turn: turn * .pi / 180, isLarge: isLarge, sweeps: sweeps)
                now = end
            case Letter.z:
                path.closeSubpath()
                now = start
            default:
                return path
            }
        }
        return path
    }

    /// 楕円の弧を、曲線に直して足す
    private static func arc(_ path: CGMutablePath, from: CGPoint, to: CGPoint, rx: Double, ry: Double, turn: Double, isLarge: Bool, sweeps: Bool) {
        guard rx > 0, ry > 0, from != to else { return path.addLine(to: to) }
        let c = cos(turn), s = sin(turn)
        let dx = (from.x - to.x) / 2, dy = (from.y - to.y) / 2
        let x1 = c * dx + s * dy, y1 = c * dy - s * dx
        let over = x1 * x1 / (rx * rx) + y1 * y1 / (ry * ry)
        let grow = over > 1 ? over.squareRoot() : 1
        let a = rx * grow, b = ry * grow
        let top = a * a * b * b - a * a * y1 * y1 - b * b * x1 * x1
        let bottom = a * a * y1 * y1 + b * b * x1 * x1
        let k = (max(0, top) / bottom).squareRoot() * (isLarge == sweeps ? -1 : 1)
        let cx1 = k * a * y1 / b, cy1 = -k * b * x1 / a
        let cx = c * cx1 - s * cy1 + (from.x + to.x) / 2, cy = s * cx1 + c * cy1 + (from.y + to.y) / 2
        let first = atan2((y1 - cy1) / b, (x1 - cx1) / a)
        var sweep = atan2((-y1 - cy1) / b, (-x1 - cx1) / a) - first
        if sweeps, sweep < 0 { sweep += 2 * .pi }
        if !sweeps, sweep > 0 { sweep -= 2 * .pi }
        let pieces = max(1, Int((abs(sweep) / (.pi / 2)).rounded(.up)))
        let step = sweep / Double(pieces), t = 4 / 3 * tan(step / 4)
        func place(_ x: Double, _ y: Double) -> CGPoint {
            let u = a * x, v = b * y
            return CGPoint(x: cx + c * u - s * v, y: cy + s * u + c * v)
        }
        var angle = first
        for _ in 0..<pieces {
            let next = angle + step
            path.addCurve(
                to: place(cos(next), sin(next)), control1: place(cos(angle) - t * sin(angle), sin(angle) + t * cos(angle)),
                control2: place(cos(next) + t * sin(next), sin(next) - t * cos(next)))
            angle = next
        }
    }

    /// 命令の文字。Swift Playground のプレビューは、1 文字だけの文字列リテラルで壊れるので、番号で書く。
    private enum Letter {
        static let m: UInt8 = 0x4D, l: UInt8 = 0x4C, h: UInt8 = 0x48, v: UInt8 = 0x56, c: UInt8 = 0x43, s: UInt8 = 0x53
        static let q: UInt8 = 0x51, t: UInt8 = 0x54, a: UInt8 = 0x41, z: UInt8 = 0x5A
        static let small: UInt8 = 0x61, smallL: UInt8 = 0x6C
    }

    private struct Reader {
        var bytes: [UInt8]
        var index = 0

        init(bytes: [UInt8]) { self.bytes = bytes }

        private mutating func skip() {
            while index < bytes.count, bytes[index] == 32 || bytes[index] == 44 || bytes[index] == 10 || bytes[index] == 13 || bytes[index] == 9 { index += 1 }
        }

        /// 次の命令。数が続いていれば、前と同じ命令を繰り返す。
        mutating func command(after last: UInt8) -> UInt8? {
            skip()
            guard index < bytes.count else { return nil }
            let byte = bytes[index]
            if byte >= 65 {
                index += 1
                return byte
            }
            return last == 0 ? nil : last
        }

        /// 弧の印は、間をあけずに「01」と書いてあることがある
        mutating func flag() -> Bool {
            skip()
            guard index < bytes.count else { return false }
            index += 1
            return bytes[index - 1] == 49
        }

        mutating func number() -> Double {
            skip()
            var sign = 1.0, value = 0.0
            if index < bytes.count, bytes[index] == 45 || bytes[index] == 43 {
                if bytes[index] == 45 { sign = -1 }
                index += 1
            }
            while index < bytes.count, bytes[index] >= 48, bytes[index] <= 57 {
                value = value * 10 + Double(bytes[index] - 48)
                index += 1
            }
            if index < bytes.count, bytes[index] == 46 {
                index += 1
                var place = 0.1
                while index < bytes.count, bytes[index] >= 48, bytes[index] <= 57 {
                    value += Double(bytes[index] - 48) * place
                    place /= 10
                    index += 1
                }
            }
            return sign * value
        }
    }
}
