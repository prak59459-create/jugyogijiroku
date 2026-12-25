import Foundation

/// 文字起こしを直した時に、正しい語と聞き間違いを辞書に覚える
public enum GlossaryLearner {
    public struct Pair: Equatable, Sendable {
        public var word: String
        /// 次から直してよい聞き間違い。ふつうの言葉と同じかもしれない短いものは覚えない。
        public var misheard: String?
    }

    static func pairs(from old: String, to new: String) -> [Pair] {
        let a = Array(old), b = Array(new)
        var pairs: [Pair] = []
        for change in TextDiff.changes(from: old, to: new) {
            // 言葉の途中だけを直した時は、言葉全体を覚える
            let word = String(b[widen(change.newPlace, in: b)]), wrong = String(a[widen(change.place, in: a)])
            guard word.count >= 2, word.count <= 24, word.contains(where: Letters.isTerm), !word.allSatisfy(\.isNumber) else { continue }
            let pair = Pair(word: word, misheard: isSafe(wrong, for: word) ? wrong : nil)
            if !pairs.contains(pair) { pairs.append(pair) }
        }
        return pairs
    }

    /// 前後の漢字・カタカナ・英字まで広げる
    private static func widen(_ range: Range<Int>, in text: [Character]) -> Range<Int> {
        var start = range.lowerBound, end = range.upperBound
        while start > 0, Letters.isTerm(text[start - 1]) { start -= 1 }
        while end < text.count, Letters.isTerm(text[end]) { end += 1 }
        // 何も変えていない所を広げただけなら、元のまま
        return start < end ? start..<end : range
    }

    private static func isSafe(_ wrong: String, for word: String) -> Bool {
        guard wrong != word, wrong.count >= 2, !wrong.allSatisfy(\.isNumber) else { return false }
        // ひらがなだけの短い語は、ほかの所のふつうの言葉まで直してしまう
        return wrong.count >= 3 || wrong.contains { Letters.isKanji($0) || Letters.isKatakana($0) }
    }
}

extension Glossary {
    /// 直した文から語を覚え、覚えた語を返す
    @discardableResult
    public mutating func learn(from old: String, to new: String, subject: String) -> [String] {
        var learned: [String] = []
        for pair in GlossaryLearner.pairs(from: old, to: new) {
            if let index = entries.firstIndex(where: { $0.word == pair.word && ($0.subject.isEmpty || $0.subject == subject) }) {
                guard let wrong = pair.misheard, !entries[index].misheard.contains(wrong) else { continue }
                entries[index].misheard.append(wrong)
            } else {
                entries.append(GlossaryEntry(word: pair.word, misheard: pair.misheard.map { [$0] } ?? [], subject: subject))
            }
            learned.append(pair.word)
        }
        return learned
    }

    /// まだ入っていない語を足し、足した数を返す
    @discardableResult
    public mutating func add(_ words: [String], subject: String) -> Int {
        var count = 0
        for word in words where !word.isEmpty && !entries.contains(where: { $0.word == word && ($0.subject.isEmpty || $0.subject == subject) }) {
            entries.append(GlossaryEntry(word: word, subject: subject))
            count += 1
        }
        return count
    }
}

/// 教科書の目次や単元の名前を貼った文から、用語の候補を取り出す
public enum TermExtractor {
    /// 用語ではない、目次によく出る言葉
    static let common: Set<String> = [
        "ページ", "単元", "章", "節", "まとめ", "練習", "問題", "確認", "学習", "目次", "教科書", "演習", "発展", "資料", "コラム", "付録",
        "索引", "解答", "解説", "例題", "復習", "予習", "課題", "第", "部", "編", "回", "課", "Lesson", "Unit", "Part", "Chapter",
    ]

    public static func terms(in text: String, known: Set<String> = []) -> [String] {
        var found: [String] = []
        for line in text.components(separatedBy: .newlines) {
            // 行の頭の「第 1 章」「1.2」「(3)」などの番号を除く
            let plain = line.replacing(#/^\s*(?:第\s*[0-9０-９一二三四五六七八九十百]+\s*[章節編部回課]|[0-9０-９]+(?:[.．\-][0-9０-９]+)*[.．、)）]?|[(（][0-9０-９]+[)）]|[①-⑳])\s*/#, with: "")
            for run in Letters.runs(of: plain) where run.count >= 2 && !common.contains(run) && !known.contains(run) && !found.contains(run) {
                guard !run.allSatisfy({ $0.isNumber || $0.isPunctuation }) else { continue }
                found.append(run)
            }
        }
        return found
    }
}
