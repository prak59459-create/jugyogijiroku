import CoreGraphics
import Foundation

/// 手で描いた絵と、その動き。docs/design の試し見で描いたものを、そのまま使う。
/// SwiftUI の部品で 1 つずつ書くと、iPad でのコンパイルに時間とメモリがかかるので、絵はデータで持つ。
struct Art: Decodable, Sendable {
    /// 絵の幅と高さ
    var size: [Double]
    /// 動かさない時に見せる時刻（秒）
    var still: Double?
    var nodes: [Node]

    /// 絵の部品。形、まとまり、字のどれか。
    final class Node: Decodable, Sendable {
        let x: Double?, y: Double?
        /// 回す時と、大きさを変える時の中心
        let px: Double?, py: Double?
        let r: Double?, s: Double?, sx: Double?, sy: Double?, o: Double?
        /// SVG と同じ書き方の形
        let d: String?
        let f: Paint?, st: Paint?
        let w: Double?, d0: Double?, d1: Double?, dp: Double?
        let cap: String?, join: String?
        let dash: [Double]?
        let eo: Bool?
        let t: String?, font: String?, al: String?
        let size: Double?, sp: Double?
        let clip: String?
        let mask: Node?
        let c: [Node]?
        let a: [String: Motion]?
        let bind: [String: Binding]?
    }

    /// 塗り方。色の名前か、色の移り変わりか、模様。
    enum Paint: Decodable, Sendable {
        case color(String)
        case linear([Double], [Stop])
        case radial([Double], [Stop])
        case tile(name: String, tint: String, scale: Double)

        struct Stop: Decodable, Sendable {
            var at: Double
            var color: String

            init(from decoder: any Decoder) throws {
                var list = try decoder.unkeyedContainer()
                at = try list.decode(Double.self)
                color = try list.decode(String.self)
            }
        }

        private enum Key: String, CodingKey { case lin, rad, stops, tile, tint, k }

        init(from decoder: any Decoder) throws {
            if let name = try? decoder.singleValueContainer().decode(String.self) {
                self = .color(name)
                return
            }
            let box = try decoder.container(keyedBy: Key.self)
            if let line = try box.decodeIfPresent([Double].self, forKey: .lin) {
                self = .linear(line, try box.decode([Stop].self, forKey: .stops))
            } else if let circle = try box.decodeIfPresent([Double].self, forKey: .rad) {
                self = .radial(circle, try box.decode([Stop].self, forKey: .stops))
            } else {
                self = .tile(
                    name: try box.decode(String.self, forKey: .tile), tint: try box.decode(String.self, forKey: .tint),
                    scale: try box.decodeIfPresent(Double.self, forKey: .k) ?? 0.5)
            }
        }
    }

    /// 1 つの性質の動き
    struct Motion: Decodable, Sendable {
        /// 始まりと長さ（秒）
        var b: Double?
        var d: Double
        /// 値の時刻（0 から 1）と、値と、その間の変わり方
        var t: [Double]?
        var v: [Value]
        var e: Ease?
        /// 繰り返す回数。0 なら、ずっと。
        var n: Double?
        /// 行って、戻る
        var alt: Bool?
    }

    enum Value: Decodable, Sendable {
        case number(Double)
        case text(String)

        init(from decoder: any Decoder) throws {
            let box = try decoder.singleValueContainer()
            if let number = try? box.decode(Double.self) { self = .number(number) } else { self = .text(try box.decode(String.self)) }
        }

        var number: Double { if case .number(let number) = self { number } else { 0 } }
        var text: String { if case .text(let text) = self { text } else { "" } }
    }

    /// 変わり方。全部に同じものか、区切りごとに違うもの。
    enum Ease: Decodable, Sendable {
        case one(Curve)
        case each([Curve])

        init(from decoder: any Decoder) throws {
            if let curve = try? Curve(from: decoder) { self = .one(curve) } else { self = .each(try [Curve](from: decoder)) }
        }

        func curve(_ index: Int) -> Curve {
            switch self {
            case .one(let curve): curve
            case .each(let curves): index < curves.count ? curves[index] : Curve.linear
            }
        }
    }

    struct Curve: Decodable, Sendable, Equatable {
        /// 3 次ベジェの 2 つの点。空なら、次の値まで止まっている。
        var points: [Double]

        static let linear = Curve(points: [0, 0, 1, 1])

        init(points: [Double]) { self.points = points }

        init(from decoder: any Decoder) throws {
            let box = try decoder.singleValueContainer()
            if let name = try? box.decode(String.self) {
                points = Curve.named[name] ?? [0, 0, 1, 1]
            } else {
                points = try box.decode([Double].self)
                guard points.count == 4 else { throw DecodingError.dataCorruptedError(in: box, debugDescription: "曲線の点は 4 つ") }
            }
        }

        private static let named: [String: [Double]] = [
            "lin": [0, 0, 1, 1], "in": [0.42, 0, 1, 1], "out": [0, 0, 0.58, 1], "io": [0.42, 0, 0.58, 1],
            "soft": [0.25, 0.1, 0.25, 1], "quint": [0.22, 1, 0.36, 1], "expo": [0.16, 1, 0.3, 1], "back": [0.34, 1.56, 0.64, 1],
            "anti": [0.36, 0, 0.66, -0.56], "sine": [0.37, 0, 0.63, 1], "heavy": [0.7, 0, 0.84, 0], "hold": [],
        ]
    }

    /// 音の大きさなど、外から来る 0 から 1 の値で動かす
    struct Binding: Decodable, Sendable {
        var input: String
        var from: Double
        var to: Double

        init(from decoder: any Decoder) throws {
            var list = try decoder.unkeyedContainer()
            input = try list.decode(String.self)
            from = try list.decode(Double.self)
            to = try list.decode(Double.self)
        }

        func value(_ ratio: Double) -> Double { from + (to - from) * min(max(ratio, 0), 1) }
    }

    var bounds: CGRect { CGRect(x: 0, y: 0, width: size[0], height: size[1]) }
}
