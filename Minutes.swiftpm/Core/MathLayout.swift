import Foundation
import MinutesEngine

/// 数式の書き方。「a/b」を分数に、「√x」をルートにして、教科書のように並べるための区切り。
public enum MathLayout {
    public enum Piece: Equatable, Sendable {
        case text(String)
        case fraction(String, String)
        case root(String)
    }

    /// 「a/b」「(x+1)/2」「√2」「√(x+1)」
    private static let pattern = #/(?<top>\([^()]+\)|[A-Za-z0-9.]+)/(?<bottom>\([^()]+\)|[A-Za-z0-9.]+)|√(?<root>\([^()]+\)|[A-Za-z0-9.]+)/#

    public static func hasMath(_ text: String) -> Bool { text.contains(pattern) }

    public static func pieces(_ text: String) -> [Piece] {
        var pieces: [Piece] = [], rest = text[...]
        func bare(_ part: Substring?) -> String {
            guard let part else { return "" }
            return part.hasPrefix("(") && part.hasSuffix(")") ? String(part.dropFirst().dropLast()) : String(part)
        }
        while let match = rest.firstMatch(of: pattern) {
            if match.range.lowerBound > rest.startIndex { pieces.append(.text(String(rest[rest.startIndex..<match.range.lowerBound]))) }
            if let root = match.output.root {
                pieces.append(.root(bare(root)))
            } else {
                pieces.append(.fraction(bare(match.output.top), bare(match.output.bottom)))
            }
            rest = rest[match.range.upperBound...]
        }
        if !rest.isEmpty { pieces.append(.text(String(rest))) }
        return pieces
    }
}
