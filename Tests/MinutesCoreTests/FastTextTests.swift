import Foundation
import Testing
@testable import MinutesCore

/// 速くした読み方と探し方が、正規表現や Foundation を使った分かりやすい書き方と、同じ結果になるか
@Suite struct FastTextTests {
    /// いつも同じ順で出る乱数
    private struct Dice: RandomNumberGenerator {
        var state: UInt64 = 20_270_412

        mutating func next() -> UInt64 {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var value = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }
    }

    /// parts をでたらめにつなげた文
    private func texts(_ parts: [String], length: Int, count: Int) -> [String] {
        var dice = Dice()
        return (0..<count).map { _ -> String in
            let size = Int.random(in: 1...length, using: &dice)
            return (0..<size).map { _ -> String in parts.randomElement(using: &dice) ?? "" }.joined()
        }
    }

    // MARK: 議事録の行

    private let heading = #/#{3,6}\s+/#
    private let check = #/[-*]\s*\[([ xX])\]\s*/#
    private let bullet = #/[-*]\s+|・\s*/#
    private let number = #/([0-9]+)[.)]\s+/#
    private let wrapped = #/[（(]((?:\s*[\[【［][0-9]{1,3}:[0-5][0-9][^\]】］]{0,10}[\]】］]\s*[、,]?)+)\s*[）)]/#
    private let time = #/\s*[\[【［]{1,2}([0-9]{1,3}:[0-5][0-9])(?:\s*[-–〜~]\s*[0-9]{1,3}:[0-5][0-9])?[\]】］]{1,2}(?:\s*[-–〜~、,]\s*(?=[\[【［]))?/#

    /// 正規表現で読む NoteLine
    private func slowNote(_ line: String) -> NoteLine {
        var note = NoteLine("")
        let spaces = line.prefix { $0 == Character(" ") || $0 == Character("\t") || $0 == Character("　") }
        note.indent = min(spaces.reduce(0) { $0 + ($1 == Character(" ") ? 1 : 2) } / 2, 4)
        var rest = String(line.dropFirst(spaces.count))
        if let match = rest.prefixMatch(of: heading) {
            note.kind = .heading
            rest.removeSubrange(match.range)
        } else if let match = rest.prefixMatch(of: check) {
            note.kind = .check(match.1 != " ")
            rest.removeSubrange(match.range)
        } else if let match = rest.prefixMatch(of: bullet) {
            note.kind = .bullet
            rest.removeSubrange(match.range)
        } else if let match = rest.prefixMatch(of: number) {
            note.kind = .number(String(match.1))
            rest.removeSubrange(match.range)
        }
        rest = rest.replacing(wrapped) { String($0.1) }
        note.times = rest.matches(of: time).compactMap { Clock.seconds($0.1) }
        note.text = rest.replacing(time, with: "").trimmingCharacters(in: .whitespaces)
        return note
    }

    @Test func readsLinesLikePatterns() {
        let parts = [
            "[", "【", "［", "]", "】", "］", "(", "（", ")", "）", " ", "　", "、", "-", "–", "〜", "12:34", "1:05", "123:59", "1234:50", "9:7", "光", "x", "#", "###", "*", "・", "3", ".",
            "[02:40]", "[20:10-20:18]", "（[09:00]）", "【[07:15]】", "- [ ] ", "- [x] ", "- ", "12. ", "### ",
        ]
        for line in texts(parts, length: 10, count: 700) { #expect(NoteLine(line) == slowNote(line), "「\(line)」") }
    }

    @Test func removesTimesLikePatterns() {
        let times = #/\s*[\[【［][0-9:\-–〜~\s]+[\]】］]/#
        for line in texts(["[", "【", "]", "］", " ", "-", "〜", "12:34", "光", "3", "[02:40]", "【20:10-20:18】", "[ ]"], length: 10, count: 700) {
            #expect(MinutesText.withoutTimes(line) == line.replacing(times, with: ""), "「\(line)」")
        }
    }

    @Test func splitsLines() {
        for text in ["", "a", "\n", "a\n", "\na\n\nb", "光\n影\n", "## 要点\n\n- 光"] { #expect(text.splitLines == text.components(separatedBy: "\n")) }
    }

    // MARK: 言葉

    /// 分けて書いた濁点（NFD）、半角のカタカナ、形の違う漢字（U+FA10）、温度の K（U+212A）でも、同じものを見つける
    @Test func findsLikeFoundation() {
        let texts = [
            "", "二次関数のグラフ", "２次関数と、ＤＮＡ", "2次関数とdna", "ﾌﾟﾛｸﾞﾗﾑとﾃﾞｰﾀ", "プログラムとデータ", "プログラムが動く".decomposedStringWithCanonicalMapping, "大\u{FA10}さん", "大塚さん",
            "273\u{212A}で溶ける", "273Kで溶ける", "stra\u{DF}e", "STRASSE", "墾田永年\n私財法（743年）", "C++とC#", "か\u{3099}とか", "光\u{FE0F}", "caf\u{E9}と cafe\u{301}", "「頂点」と\"引用\"", "end", "ＥＮＤ",
        ]
        let words = [
            "関数", "2次", "２次関数", "DNA", "ｄｎａ", "プログラム", "ﾌﾟﾛｸﾞﾗﾑ", "ぷろぐらむ", "データ", "塚", "273k", "k", "ss", "strasse", "永年私財", "私財法", "法（", "743", "c+", "+", "C#", "か", "が", "動く", "光", "cafe", "café", "\"引用", "e", "nd",
        ]
        let options: String.CompareOptions = [.caseInsensitive, .widthInsensitive]
        for word in words {
            let search = SearchWord(word)
            for text in texts {
                let expected = text.components(separatedBy: "\n").contains { $0.range(of: word, options: options) != nil }
                #expect(search.isIn(text) == expected, "「\(text)」から「\(word)」")
            }
        }
    }

    @Test func findsManyWordsLikeContains() {
        let words = Set(texts(["光", "学", "の", "A"], length: 5, count: 60)), finder = WordFinder(words)
        for text in texts(["光", "学", "の", "A", "B", "𠮷"], length: 40, count: 60) {
            #expect(finder.words(in: text) == words.filter { text.contains($0) }, "「\(text)」")
        }
    }

    @Test func cutsRunsLikeCharacters() {
        /// 1 文字ずつ見て、用語に使う文字の続きを取り出す
        func slowRuns(_ text: String) -> [String] {
            text.split { !Letters.isTerm($0) }.map { run -> String in
                String(run.drop { $0 == Character("・") }.reversed().drop { $0 == Character("・") }.reversed())
            }.filter { !$0.isEmpty }
        }
        let parts = ["光", "ガ".decomposedStringWithCanonicalMapping, "葛\u{E0100}", "・", "ー", "ｱ", "A", "z", "９", "ｂ", "7", "の", "、", "々", "〆", "𠮷", "\u{FA10}", " ", "@", "［", "゛", "é", "\u{3400}"]
        for text in texts(parts, length: 12, count: 700) { #expect(Letters.runs(of: text) == slowRuns(text), "「\(text)」") }
    }

    /// つなげて読んでも、1 つずつ読んだ時と同じ所に、同じ読みが入る
    @Test func readsManyWordsLikeOne() {
        let words = ["屈折", "荘園", "墾田永年私財法", "DNA", "", "三平方の定理", "はる", "カタカナ", "・", "生物", "上手", "市場", "2次関数", "二酸化炭素", "太宰治"]
        #expect(Reading.romaji(all: words) == words.map { Reading.romaji($0) })
        #expect(Reading.romaji(all: []).isEmpty)
        // 500 語ずつに分ける境目でも、ずれない
        let many = (0..<1100).map { words[$0 % words.count] }, readings = Reading.romaji(all: many)
        #expect(readings.count == 1100)
        for place in [0, 499, 500, 501, 999, 1000, 1099] { #expect(readings[place] == Reading.romaji(many[place]), "\(place)「\(many[place])」") }
    }
}
