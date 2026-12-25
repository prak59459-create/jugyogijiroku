import Foundation

/// 長い文字起こしを、話題ごとに分けて見出しを付ける。
/// 近くで使われる言葉が変わった所を区切りとし（TextTiling と同じ考え方）、「次に」などの言葉があれば区切りやすくする。
public enum TopicSplitter {
    /// 1 まとまりの長さ（秒）
    private static let block = 45.0
    /// 話題を、これより短く分けない（秒）
    static let shortest = 180.0
    private static let cues = #/^(?:次に|次は|では次|じゃあ次|それでは|それじゃ|続いて|さて|ここから|今度は)/#

    public static func topics(in utterances: [Utterance]) -> [Topic] {
        let spoken = utterances.filter { $0.aside != true && !$0.text.isEmpty }
        guard let first = spoken.first, let last = spoken.last else { return [] }
        // 時間で区切ったまとまりごとの、言葉の数
        var blocks: [Block] = []
        for utterance in spoken {
            if blocks.isEmpty || utterance.start - blocks[blocks.count - 1].start >= block {
                blocks.append(Block(start: utterance.start, cue: utterance.text.contains(cues)))
            }
            for word in Letters.runs(of: utterance.text) where word.count >= 2 { blocks[blocks.count - 1].words[word, default: 0] += 1 }
        }
        var starts = [first.start]
        if blocks.count >= 4, last.end - first.start >= shortest * 2 {
            // 区切りの前後 2 まとまりずつの似かた
            let similarities = (1..<blocks.count).map { gap -> Double in
                let before = merged(blocks[max(0, gap - 2)..<gap]), after = merged(blocks[gap..<min(blocks.count, gap + 2)])
                return cosine(before, after)
            }
            let depths = similarities.indices.map { index -> Double in
                var left = similarities[index], right = similarities[index]
                for value in similarities[...index].reversed() { if value >= left { left = value } else { break } }
                for value in similarities[index...] { if value >= right { right = value } else { break } }
                let bonus: Double = blocks[index + 1].cue ? 0.2 : 0
                return left + right - 2 * similarities[index] + bonus
            }
            var sum = 0.0, squares = 0.0
            for depth in depths { sum += depth }
            let mean = sum / Double(depths.count)
            for depth in depths { squares += (depth - mean) * (depth - mean) }
            let spread = (squares / Double(depths.count)).squareRoot()
            // 深い所から、短くなりすぎない所だけを選ぶ。同じ話の中でも言葉は少しずつ変わるので、ほかより目立って深い所に限る。
            for index in depths.indices.sorted(by: { depths[$0] > depths[$1] }) where depths[index] > max(mean + spread / 2, 0.15) {
                let time = blocks[index + 1].start
                if starts.allSatisfy({ abs($0 - time) >= shortest }), last.end - time >= shortest / 2 { starts.append(time) }
            }
            starts.sort()
        }
        // 見出しは、その話題でよく使われ、ほかの話題ではあまり使われない言葉
        let groups = starts.indices.map { index -> [String: Int] in
            let end = index + 1 < starts.count ? starts[index + 1] : .infinity
            return merged(blocks.filter { $0.start >= starts[index] && $0.start < end })
        }
        return starts.indices.map { index -> Topic in
            let best = titles(of: groups[index], among: groups)
            return Topic(start: starts[index], title: best.isEmpty ? "話題 \(index + 1)" : best.joined(separator: "・"))
        }
    }

    private struct Block {
        var start: Double
        var words: [String: Int] = [:]
        var cue: Bool
    }

    /// その話題を表す言葉を、2 つまで
    private static func titles(of words: [String: Int], among groups: [[String: Int]]) -> [String] {
        var scored: [(word: String, score: Double)] = []
        for (word, count) in words where !TermExtractor.common.contains(word) {
            let elsewhere = groups.filter { $0[word] != nil }.count
            let rarity: Double = log(Double(groups.count + 1) / Double(elsewhere))
            let length: Double = 1 + Double(min(word.count, 6)) / 6
            scored.append((word, Double(count) * rarity * length))
        }
        scored.sort { a, b in a.score == b.score ? a.word < b.word : a.score > b.score }
        return scored.prefix(2).map(\.word)
    }

    private static func merged(_ blocks: some Sequence<Block>) -> [String: Int] {
        var result: [String: Int] = [:]
        for block in blocks {
            for (word, count) in block.words { result[word, default: 0] += count }
        }
        return result
    }

    private static func cosine(_ a: [String: Int], _ b: [String: Int]) -> Double {
        var dot = 0, lengthA = 0, lengthB = 0
        for (word, count) in a {
            dot += count * (b[word] ?? 0)
            lengthA += count * count
        }
        for count in b.values { lengthB += count * count }
        let size = (Double(lengthA) * Double(lengthB)).squareRoot()
        return size > 0 ? Double(dot) / size : 0
    }
}

/// 文字起こしの中の話題
public struct Topic: Codable, Equatable, Hashable, Sendable {
    /// 録音の先頭からの秒数
    public var start: Double
    public var title: String
}
