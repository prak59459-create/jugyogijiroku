import Foundation
import MinutesEngine

// 1 年分の議事録は 200 万字、文字起こしは 1,000 万字を超える。
// 1 文字ずつの読み方や Foundation の検索では待たせるので、文字のバイト（UTF-8）のまま探す。

extension String {
    /// 改行で分ける。components(separatedBy: "\n") と同じ結果を、速く出す。
    var splitLines: [String] {
        var text = self
        return text.withUTF8 { bytes in
            TextBytes.lines(UnsafeRawBufferPointer(bytes)).map { String(decoding: $0, as: UTF8.self) }
        }
    }
}

enum TextBytes {
    /// 改行で分けた所
    static func lines(_ bytes: UnsafeRawBufferPointer) -> [UnsafeRawBufferPointer] {
        guard let start = bytes.baseAddress else { return [bytes] }
        var lines: [UnsafeRawBufferPointer] = [], place = 0
        while let found = memchr(start + place, 0x0A, bytes.count - place) {
            let end = start.distance(to: UnsafeRawPointer(found))
            lines.append(UnsafeRawBufferPointer(start: start + place, count: end - place))
            place = end + 1
        }
        lines.append(UnsafeRawBufferPointer(start: start + place, count: bytes.count - place))
        return lines
    }

    static func contains(_ word: [UInt8], in bytes: UnsafeRawBufferPointer) -> Bool { place(of: word, in: bytes, from: 0) != nil }

    /// from から後で、初めに出てくる場所
    private static func place(of word: [UInt8], in bytes: UnsafeRawBufferPointer, from: Int) -> Int? {
        word.withUnsafeBytes { part -> Int? in
            guard let start = bytes.baseAddress, let first = part.baseAddress, from < bytes.count,
                  let found = memmem(start + from, bytes.count - from, first, part.count) else { return nil }
            return start.distance(to: UnsafeRawPointer(found))
        }
    }

    /// 英字の続き（小文字で渡す）があるか。大文字でもよい。
    /// - Parameter isFile: 文字起こしのファイル。項目の名前（"text": など）は、話した言葉ではないので飛ばす。
    static func containsLetters(_ word: [UInt8], in bytes: UnsafeRawBufferPointer, isFile: Bool) -> Bool {
        guard let start = bytes.baseAddress, let first = word.first else { return false }
        for head in [first, first - 0x20] {
            var place = 0
            while place + word.count <= bytes.count, let found = memchr(start + place, Int32(head), bytes.count - word.count - place + 1) {
                let low = start.distance(to: UnsafeRawPointer(found))
                var same = 1
                while same < word.count, bytes[low + same] | 0x20 == word[same] { same += 1 }
                if same == word.count, !isFile || !isName(low, low + same, in: bytes) { return true }
                place = low + 1
            }
        }
        return false
    }

    /// JSON の中の、{ } の始まる場所。文の中の " は \" と書かれるので、{" と項目の名前が続くのは、始まりだけ。「…{」で終わる文では、" の次が記号になる。
    static func objectStarts(_ bytes: UnsafeRawBufferPointer) -> [Int] {
        let head = Array("{\"".utf8)
        var starts: [Int] = [], from = 0
        while let place = place(of: head, in: bytes, from: from) {
            from = place + head.count
            if from < bytes.count, isLetter(bytes[from]) { starts.append(place) }
        }
        return starts
    }

    /// start の { と対になる } の、次の場所
    static func objectEnd(_ bytes: UnsafeRawBufferPointer, from start: Int) -> Int? {
        var place = start, depth = 0, isText = false
        while place < bytes.count {
            let byte = bytes[place]
            if isText {
                // \ の次の文字は、文の終わりの " ではない
                if byte == 0x5C { place += 1 } else if byte == 0x22 { isText = false }
            } else if byte == 0x22 {
                isText = true
            } else if byte == 0x7B {
                depth += 1
            } else if byte == 0x7D {
                depth -= 1
                if depth == 0 { return place + 1 }
            }
            place += 1
        }
        return nil
    }

    private static func isLetter(_ byte: UInt8) -> Bool { byte | 0x20 >= 0x61 && byte | 0x20 <= 0x7A }

    /// ファイルの項目の名前（"text":）か、話した人の印（"speaker":"teacher"）の中
    private static func isName(_ low: Int, _ high: Int, in bytes: UnsafeRawBufferPointer) -> Bool {
        func byte(_ place: Int) -> UInt8 { bytes.indices.contains(place) ? bytes[place] : 0 }
        var low = low - 1, high = high
        while isLetter(byte(low)) { low -= 1 }
        while isLetter(byte(high)) { high += 1 }
        guard byte(low) == 0x22, byte(high) == 0x22 else { return false }
        if byte(high + 1) == 0x3A { return true }
        let before = Array("\"speaker\":".utf8)
        return low >= before.count && before.indices.allSatisfy { bytes[low - before.count + $0] == before[$0] }
    }
}

/// 探す言葉 1 つ。大文字と小文字、全角と半角を区別しない。
/// 濁点は区別する（区別しないと「が」と「か」が同じになる）。
///
/// 初めに文字のバイトを見て、確かに無い所を除く。残った行だけを Foundation で確かめるので、見つかるものは、Foundation だけで探した時と同じ。
struct SearchWord: Sendable {
    private enum Kind {
        case kanji, kana, katakana, digit, letter, other

        init(_ code: UInt32) {
            switch code {
            case 0x30...0x39: self = .digit
            case 0x61...0x7A: self = .letter
            case 0x3041...0x3096, 0x309D...0x309F: self = .kana
            case 0x30A1...0x30FF: self = .katakana
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0x3005...0x3006, 0x20000...0x3FFFF: self = .kanji
            default: self = .other
            }
        }
    }

    private static let options: String.CompareOptions = [.caseInsensitive, .widthInsensitive]
    /// 温度の K（U+212A）、長い s（U+017F）、ß（U+00DF）
    private static let rareLetters: [[UInt8]] = [[0xE2, 0x84, 0xAA], [0xC5, 0xBF], [0xC3, 0x9F]]
    /// 文字と分けて書いた濁点と半濁点
    private static let voicedMarks: [[UInt8]] = [[0xE3, 0x82, 0x99], [0xE3, 0x82, 0x9A]]

    private let text: String
    /// 漢字、かな、数字の続き。このままのバイトで出てくる。
    private let fixed: [[UInt8]]
    /// 英字の続き（小文字）
    private let letters: [[UInt8]]
    private let hasKanji: Bool
    private let hasKatakana: Bool
    private let hasLatin: Bool
    private let hasVoiced: Bool

    init(_ text: String) {
        self.text = text
        let folded = text.folding(options: SearchWord.options, locale: nil).precomposedStringWithCanonicalMapping
        var fixed: [[UInt8]] = [], letters: [[UInt8]] = [], kinds: Set<Kind> = [], last = Kind.other
        for scalar in folded.unicodeScalars {
            let kind = Kind(scalar.value), bytes = Array(String(Character(scalar)).utf8)
            switch kind {
            case .other:
                break
            case .letter:
                if last != .letter { letters.append([]) }
                letters[letters.count - 1] += bytes
            case .kanji, .kana, .katakana, .digit:
                if last == .letter || last == .other { fixed.append([]) }
                fixed[fixed.count - 1] += bytes
            }
            kinds.insert(kind)
            last = kind
        }
        self.fixed = fixed
        self.letters = letters
        hasKanji = kinds.contains(.kanji)
        hasKatakana = kinds.contains(.katakana)
        hasLatin = kinds.contains(.letter) || kinds.contains(.digit)
        hasVoiced = folded.decomposedStringWithCanonicalMapping.unicodeScalars.contains { $0.value == 0x3099 || $0.value == 0x309A }
    }

    /// 文に出てくるか
    func isIn(_ text: String) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            let all = UnsafeRawBufferPointer(bytes)
            // 言葉の中に改行はないので、行ごとに確かめればよい
            return mayBeIn(all) && TextBytes.lines(all).contains { mayBeIn($0) && place(in: String(decoding: $0, as: UTF8.self)) != nil }
        }
    }

    /// 1 行の中で、初めに出てくる所
    func place(in line: String) -> Range<String.Index>? { line.range(of: text, options: SearchWord.options) }

    /// バイトを見て、確かに無い時だけ false を返す
    func mayBeIn(_ bytes: UnsafeRawBufferPointer, isFile: Bool = false) -> Bool {
        guard !bytes.isEmpty else { return false }
        let isFound = fixed.allSatisfy { TextBytes.contains($0, in: bytes) } && letters.allSatisfy { TextBytes.containsLetters($0, in: bytes, isFile: isFile) }
        return isFound || hasOtherForms(bytes)
    }

    /// 同じとみなす別の書き方（全角の英数字、半角のカタカナ、形の違う漢字、分けて書いた濁点）が、文の中にあるか
    private func hasOtherForms(_ bytes: UnsafeRawBufferPointer) -> Bool {
        if hasVoiced, SearchWord.voicedMarks.contains(where: { TextBytes.contains($0, in: bytes) }) { return true }
        if !letters.isEmpty, SearchWord.rareLetters.contains(where: { TextBytes.contains($0, in: bytes) }) { return true }
        guard let start = bytes.baseAddress else { return false }
        var place = 0
        // U+F000 から U+FFFF までの文字は、0xEF で始まる 3 バイト
        while place + 2 < bytes.count, let found = memchr(start + place, 0xEF, bytes.count - 2 - place) {
            place = start.distance(to: UnsafeRawPointer(found))
            if isOtherForm(bytes[place + 1], bytes[place + 2]) { return true }
            place += 3
        }
        return false
    }

    private func isOtherForm(_ second: UInt8, _ third: UInt8) -> Bool {
        switch second {
        // U+F900〜U+FB3F: 形の違う漢字と、ﬁ などのつなげた英字
        case 0xA4...0xAC: hasKanji || !letters.isEmpty
        // U+FF10〜U+FF3A: 全角の数字と大文字
        case 0xBC: hasLatin && ((third >= 0x90 && third <= 0x99) || (third >= 0xA1 && third <= 0xBA))
        // U+FF41〜U+FF5A: 全角の小文字、U+FF65〜: 半角のカタカナ
        case 0xBD: (hasLatin && third >= 0x81 && third <= 0x9A) || (hasKatakana && third >= 0xA5)
        case 0xBE: hasKatakana && third <= 0x9F
        default: false
        }
    }
}

/// たくさんの言葉のうち、文に出てくるものを、文を 1 度読むだけで探す。
/// 言葉を 1 文字ずつの枝分かれにしておき、文のそれぞれの文字から、枝をたどれる所まで進む。
struct WordFinder {
    /// 枝の表。鍵は、枝の番号と次の文字をまとめた数（0 は空き）。同じ場所に当たった時は、次の空きに置く。
    private var keys: [Int]
    /// 鍵と同じ場所に置いた、次の枝の番号
    private var next: [Int]
    /// 枝の番号ごとの、そこで終わる言葉
    private var words: [String?] = [nil]
    /// 言葉の 1 文字目になる文字（UTF-16）
    private var heads = [Bool](repeating: false, count: 0x10000)
    private let shift: Int

    init(_ words: Set<String>) {
        let count = words.reduce(1) { $0 + $1.utf16.count }
        var size = 16, bits = 4
        // 半分は空けておく
        while size < count * 2 {
            size *= 2
            bits += 1
        }
        shift = 64 - bits
        keys = [Int](repeating: 0, count: size)
        next = [Int](repeating: 0, count: size)
        for word in words {
            var place = 0
            for unit in word.utf16.map({ Int($0) }) {
                if place == 0 { heads[unit] = true }
                let slot = slot(place, unit)
                if keys[slot] == 0 {
                    keys[slot] = WordFinder.key(place, unit)
                    next[slot] = self.words.count
                    self.words.append(nil)
                }
                place = next[slot]
            }
            if place > 0 { self.words[place] = word }
        }
    }

    private static func key(_ place: Int, _ unit: Int) -> Int { ((place &<< 16) | unit) &+ 1 }

    /// 鍵のある場所。なければ、空いている場所。
    private func slot(_ place: Int, _ unit: Int) -> Int {
        let key = WordFinder.key(place, unit), mask = keys.count &- 1
        var slot = Int(bitPattern: (UInt(bitPattern: key) &* 0x9E37_79B9_7F4A_7C15) &>> UInt(bitPattern: shift))
        while keys[slot] != 0, keys[slot] != key { slot = (slot &+ 1) & mask }
        return slot
    }

    func words(in text: String) -> Set<String> {
        let units = text.utf16.map { Int($0) }, count = units.count
        var ends: Set<Int> = [], start = 0
        while start < count {
            if heads[units[start]] {
                var place = 0, index = start
                while index < count {
                    let slot = slot(place, units[index])
                    if keys[slot] == 0 { break }
                    place = next[slot]
                    index &+= 1
                    if words[place] != nil { ends.insert(place) }
                }
            }
            start &+= 1
        }
        return Set(ends.compactMap { words[$0] })
    }
}
