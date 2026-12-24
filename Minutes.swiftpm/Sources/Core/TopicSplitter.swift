import Foundation

/// 長い文字起こしを、話題ごとに分けて見出しを付ける。
/// 近くで使われる言葉が変わった所を区切りとし（TextTiling と同じ考え方）、「次に」などの言葉があれば区切りやすくする。
enum TopicSplitter {
    /// 1 まとまりの長さ（秒）
    private static let block = 45.0
    /// 話題を、これより短く分けない（秒）
    static let shortest = 180.0
    private static let cues = #/^(?:次に|次は|では次|じゃあ次|それでは|それじゃ|続いて|さて|ここから|今度は)/#

    static func topics(in utterances: [Utterance]) -> [Topic] {
        let spoken = utterances.filter { $0.aside != true && !$0.text.isEmpty }
        guard let first = spoken.first, let last = spoken.last else { return [] }
        // 時間で区切ったまとまりごとの、言葉の数
        var blocks: [(start: Double, words: [String: Int], cue: Bool)] = []
        for utterance in spoken {
            if blocks.isEmpty || utterance.start - blocks[blocks.count - 1].start >= block {
                blocks.append((utterance.start, [:], utterance.text.contains(cues)))
            }
            for word in Letters.runs(of: utterance.text) where word.count >= 2 { blocks[blocks.count - 1].words[word, default: 0] += 1 }
        }
        var starts = [first.start]
        if blocks.count >= 4, last.end - first.start >= shortest * 2 {
            // 区切りの前後 2 まとまりずつの似かた
            let similarities = (1..<blocks.count).map { gap -> Double in
                let before = merged(blocks[max(0, gap - 2)..<gap].map(\.words)), after = merged(blocks[gap..<min(blocks.count, gap + 2)].map(\.words))
                return cosine(before, after)
            }
            let depths = similarities.indices.map { index -> Double in
                var left = similarities[index], right = similarities[index]
                for value in similarities[...index].reversed() { if value >= left { left = value } else { break } }
                for value in similarities[index...] { if value >= right { right = value } else { break } }
                return left + right - 2 * similarities[index] + (blocks[index + 1].cue ? 0.2 : 0)
            }
            let mean = depths.reduce(0, +) / Double(depths.count)
            let spread = (depths.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(depths.count)).squareRoot()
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
            return merged(blocks.filter { $0.start >= starts[index] && $0.start < end }.map(\.words))
        }
        return starts.indices.map { index in
            let words = groups[index]
            let scored = words.map { word, count -> (String, Double) in
                let elsewhere = groups.filter { $0[word] != nil }.count
                return (word, Double(count) * log(Double(groups.count + 1) / Double(elsewhere)) * (1 + Double(min(word.count, 6)) / 6))
            }
            let best = scored.filter { !TermExtractor.common.contains($0.0) }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }.prefix(2).map { $0.0 }
            return Topic(start: starts[index], title: best.isEmpty ? "話題 \(index + 1)" : best.joined(separator: "・"))
        }
    }

    private static func merged(_ parts: [[String: Int]]) -> [String: Int] {
        parts.reduce(into: [:]) { result, part in result.merge(part, uniquingKeysWith: +) }
    }

    private static func cosine(_ a: [String: Int], _ b: [String: Int]) -> Double {
        let dot = a.reduce(0.0) { $0 + Double($1.value * (b[$1.key] ?? 0)) }
        let size = (a.values.reduce(0.0) { $0 + Double($1 * $1) } * b.values.reduce(0.0) { $0 + Double($1 * $1) }).squareRoot()
        return size > 0 ? dot / size : 0
    }
}

/// 文字起こしの中の話題
struct Topic: Codable, Equatable, Hashable, Sendable {
    /// 録音の先頭からの秒数
    var start: Double
    var title: String
}
