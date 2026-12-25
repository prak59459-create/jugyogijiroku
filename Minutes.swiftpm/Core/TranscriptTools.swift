import Foundation

/// 英語の授業で、英語の文がカタカナで書かれた所
enum EnglishSpans {
    /// カタカナが多く、英語を聞き取ったらしい発言の番号
    static func candidates(in utterances: [Utterance]) -> [Int] {
        utterances.indices.filter { index in
            let letters = utterances[index].text.filter { !$0.isWhitespace && !$0.isPunctuation }
            let katakana = letters.filter(Letters.isKatakana).count
            return katakana >= 6 && Double(katakana) >= Double(letters.count) * 0.6
        }
    }

    /// 英語で聞き直した文が使えるか。短すぎたり、英字でなかったりすれば使わない。
    static func accepts(_ english: String, for japanese: String) -> Bool {
        let letters = english.filter { $0.isLetter }
        guard letters.count >= 3 else { return false }
        return Double(letters.filter(\.isASCII).count) >= Double(letters.count) * 0.9
    }
}

/// AI に、文字起こしの聞き間違いを直させる
public enum TranscriptFixer {
    /// 一度に読ませる行の数
    public static let size = 40

    public static func prompt(for utterances: ArraySlice<Utterance>, subject: String, words: [String]) -> Prompt {
        var lines: [String] = []
        for (number, utterance) in utterances.enumerated() { lines.append("\(number + 1): \(utterance.text)") }
        let glossary = words.isEmpty ? "" : "\n授業の用語: \(words.prefix(60).joined(separator: "、"))\n"
        return Prompt(
            system: "あなたは、授業の録音を文字にした文の、聞き間違いを直す係です。",
            user: """
                次は\(subject)の授業を文字にしたものです。音が似ている別の言葉に聞き間違えた所だけを直してください。
                話し言葉の言い回し、「えー」などの言葉、文の順番は変えません。分からない所は、そのままにします。
                直した行だけを「番号: 直した文」の形で書いてください。直す所がなければ「なし」とだけ書いてください。
                \(glossary)
                \(lines.joined(separator: "\n"))
                """)
    }

    /// 答えの「番号: 文」を、元の発言に当てはめる。大きく変えた行は使わない。直した行の番号を返す。
    public static func apply(_ output: String, to utterances: inout [Utterance], from start: Int, count: Int) -> [Int] {
        var changed: [Int] = []
        for line in output.components(separatedBy: .newlines) {
            guard let match = line.firstMatch(of: #/^\s*([0-9]+)\s*[:：]\s*(.+?)\s*$/#), let number = Int(match.output.1) else { continue }
            let index = start + number - 1, text = String(match.output.2)
            guard number >= 1, number <= count, index < utterances.count else { continue }
            let old = utterances[index].text
            guard text != old, !text.isEmpty, TextDiff.similarity(old, text) >= 0.6 else { continue }
            if utterances[index].original == nil { utterances[index].original = old }
            utterances[index].text = text
            // 「えー」なども書いた方にも、同じ直しを入れる
            if var full = utterances[index].full {
                for change in TextDiff.changes(from: old, to: text) where !change.old.isEmpty { full = full.replacingOccurrences(of: change.old, with: change.new) }
                utterances[index].full = full
            }
            changed.append(index)
        }
        return changed
    }
}

/// 2 つのやり方で聞いた文を比べる
public enum TranscriptComparer {
    public struct Heard: Equatable, Sendable {
        public var start: Double
        public var end: Double
        public var text: String

        public init(start: Double, end: Double, text: String) {
            self.start = start
            self.end = end
            self.text = text
        }
    }

    /// 別のやり方で聞いた文を、時間がいちばん重なる発言に付ける。ほとんど同じなら付けない。
    public static func attach(_ other: [Heard], to utterances: [Utterance]) -> [Utterance] {
        var texts = [String](repeating: "", count: utterances.count)
        for heard in other {
            let overlaps = utterances.indices.map { index in
                min(heard.end, utterances[index].end) - max(heard.start, utterances[index].start)
            }
            guard let best = overlaps.indices.max(by: { overlaps[$0] < overlaps[$1] }), overlaps[best] > 0 else { continue }
            texts[best] += heard.text
        }
        return utterances.indices.map { index in
            var utterance = utterances[index]
            let text = texts[index]
            utterance.other = text.isEmpty || TextDiff.similarity(plain(utterance.text), plain(text)) >= 0.9 ? nil : text
            return utterance
        }
    }

    /// 句読点と空白は比べない
    public static func plain(_ text: String) -> String { text.filter { !$0.isWhitespace && !$0.isPunctuation } }
}
