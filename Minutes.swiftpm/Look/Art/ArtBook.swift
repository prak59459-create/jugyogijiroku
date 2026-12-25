import CoreGraphics
import Foundation

/// デザインごとの絵と色。元は design フォルダの *.js で、node design/export.mjs で作る。
public enum ArtBook {
    /// デザインの名前から、色と絵の JSON
    static let all: [String: (colors: String, scenes: [String: String])] = [
        "board": (BoardArt.colors, BoardArt.scenes)
    ]

    /// 昼（day）と夜（night）の、色の名前と「#RRGGBB」
    static func colors(_ design: String) -> [String: [String: String]] {
        guard let text = all[design]?.colors else { return [:] }
        return (try? JSONDecoder().decode([String: [String: String]].self, from: Data(text.utf8))) ?? [:]
    }

    static func art(_ design: String, _ name: String) throws -> Art? {
        guard let text = all[design]?.scenes[name] else { return nil }
        return try JSONDecoder().decode(Art.self, from: Data(text.utf8))
    }

    /// 「#RRGGBB」か「#RRGGBBAA」
    static func color(hex: String) -> CGColor {
        let value = UInt64(hex.dropFirst(), radix: 16) ?? 0, hasAlpha = hex.count == 9
        func part(_ shift: UInt64) -> CGFloat { CGFloat((value >> shift) & 0xFF) / 255 }
        return hasAlpha
            ? CGColor(srgbRed: part(24), green: part(16), blue: part(8), alpha: part(0))
            : CGColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: 1)
    }
}
