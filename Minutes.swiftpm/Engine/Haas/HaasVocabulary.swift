import Foundation

/// 登録した用語。聞き取る時に選びやすくし、文字起こしの中では決まった書き方に直す。
/// 比べる時は、全角と半角、大文字と小文字、間の空白の違いを無視する。
/// Haas-ASR（Third Intelligence、Apache License 2.0）の Vocabulary と BoostingGuard を、時刻を保ったまま直せるように書き直したもの。
public struct HaasVocabulary: Sendable {
    public struct Word: Equatable, Sendable {
        /// 文字起こしに書く形
        public var written: String
        /// モデルが聞き取った時に書きそうな形（読みのかな、英字など）
        public var readings: [String] = []

        public init(written: String, readings: [String] = []) {
            self.written = written
            self.readings = readings
        }
    }

    public struct Match {
        public var range: Range<Int>
        public var written: String
    }

    /// 選びやすくする強さ。言葉が多いほど間違って選ぶことも増えるので、弱くする。
    let strength: Float
    /// 選びやすくする書き方
    let spellings: [String]
    private let readings: [String: [String]]
    /// 最初の文字から引く、探す形。長いものを先に試す。
    private let forms: [Unicode.Scalar: [HaasWordForm]]

    init?(_ words: [Word]) {
        var order: [String] = [], readings: [String: [String]] = [:]
        for word in words {
            let written = Self.clean(word.written)
            guard !written.isEmpty else { continue }
            var all = readings[written] ?? []
            for reading in word.readings.map(Self.clean) where !reading.isEmpty && reading != written && !all.contains(reading) { all.append(reading) }
            if readings[written] == nil { order.append(written) }
            readings[written] = all
        }
        guard !order.isEmpty else { return nil }
        self.readings = readings

        // 20 語までは 2、そこから 500 語の 1.25 まで少しずつ弱くする
        let many = min(max(log(Double(order.count) / 20) / log(25), 0), 1)
        strength = Float(((2 - 0.75 * many) * 100).rounded() / 100)

        var spellings: [String] = [], unique: [HaasWordForm] = []
        for written in order {
            for spelling in (readings[written] ?? []) + [written] {
                // かなで登録したものは、カタカナで書かれても見つける
                let katakana = Self.katakana(spelling)
                for variant in katakana == spelling ? [spelling] : [spelling, katakana] {
                    let lower = variant.lowercased()
                    if spelling != written || variant == written, !spellings.contains(lower) { spellings.append(lower) }
                    let form = HaasWordForm(variant, written: written)
                    if !form.scalars.isEmpty, !unique.contains(where: { $0.scalars == form.scalars && $0.written == written }) { unique.append(form) }
                }
            }
        }
        self.spellings = spellings
        var forms: [Unicode.Scalar: [HaasWordForm]] = [:]
        for (_, form) in unique.enumerated().sorted(by: { ($1.element.scalars.count, $0.offset) < ($0.element.scalars.count, $1.offset) }) {
            forms[form.scalars[0], default: []].append(form)
        }
        self.forms = forms
    }

    // MARK: 決まった書き方に直す

    public func find(_ scalars: [Unicode.Scalar]) -> [Match] {
        let folded = scalars.map(HaasWordForm.fold)
        var found: [Match] = [], index = 0
        while index < scalars.count {
            if let (end, form) = (forms[folded[index]] ?? []).lazy.compactMap({ form in form.end(in: folded, from: index).map { ($0, form) } }).first {
                found.append(Match(range: index..<end, written: form.written))
                index = end
            } else {
                index += 1
            }
        }
        return found
    }

    /// 見つかった用語を、登録した書き方に直す
    public func format(_ text: HaasText) -> HaasText {
        var result = HaasText(), last = 0
        for match in find(text.scalars) {
            result.append(text, last..<match.range.lowerBound)
            for scalar in match.written.unicodeScalars { result.append(scalar, at: text.frames[match.range.lowerBound]) }
            last = match.range.upperBound
        }
        result.append(text, last..<text.scalars.count)
        return result
    }

    // MARK: 選びやすくした結果を採り入れる

    /// ふつうに聞き取った plain に、用語を選びやすくして聞き取った boosted のうち、用語に当たる所だけを採り入れる。
    /// 声が無い所に用語が書かれたり、用語の後ろを聞き落としたりしていることがあるので、変わり方が大きすぎる所は plain のままにする。
    public func merge(plain: HaasText, boosted: HaasText) -> HaasText {
        guard plain.scalars != boosted.scalars else { return plain }
        let edits = HaasDifference(plain.scalars, boosted.scalars).edits
        // 用語に触れている変更をまとめる
        var groups: [(edits: ClosedRange<Int>, words: [Match])] = []
        for word in find(boosted.scalars) {
            let touching = edits.indices.filter { index in
                let edit = edits[index]
                switch edit.kind {
                case .same: return false
                case .replace, .insert: return word.range.lowerBound < edit.new.upperBound && word.range.upperBound > edit.new.lowerBound
                case .delete:
                    let place = edit.new.lowerBound
                    if word.range.lowerBound < place, place < word.range.upperBound { return true }
                    return edit.old.count <= 1 && (place == word.range.lowerBound || place == word.range.upperBound)
                }
            }
            guard let first = touching.first, let last = touching.last else { continue }
            if let group = groups.last, first <= group.edits.upperBound {
                groups[groups.count - 1] = (min(first, group.edits.lowerBound)...max(last, group.edits.upperBound), group.words + [word])
            } else {
                groups.append((first...last, [word]))
            }
        }

        var result = HaasText(), index = 0
        while index < edits.count {
            guard let group = groups.first(where: { $0.edits.lowerBound == index }) else {
                if edits[index].kind == .same { result.append(boosted, edits[index].new) } else { result.append(plain, edits[index].old) }
                index += 1
                continue
            }
            let first = edits[index], last = edits[group.edits.upperBound]
            let old = first.old.lowerBound..<last.old.upperBound, new = first.new.lowerBound..<last.new.upperBound
            if accepts(plain.scalars[old], boosted.scalars[new], new, group.words) { result.append(boosted, new) } else { result.append(plain, old) }
            index = group.edits.upperBound + 1
        }
        return result
    }

    private func accepts(_ old: ArraySlice<Unicode.Scalar>, _ new: ArraySlice<Unicode.Scalar>, _ range: Range<Int>, _ words: [Match]) -> Bool {
        // 文の切れ目をまたいで消している
        if Self.hasInnerPunctuation(old), !new.contains(where: Self.punctuation.contains) { return false }
        // 何も聞こえていなかった所に、用語が丸ごと増えている
        if old.isEmpty, range.count > 2, words.contains(where: { range.lowerBound <= $0.range.lowerBound && $0.range.upperBound <= range.upperBound }) {
            return false
        }
        // 読んだ時の長さが違いすぎる
        guard new.count - Self.spokenLength(old) <= 3 else { return false }
        let spoken = words.reduce(0) { sum, word in
            sum + (readings[word.written] ?? []).reduce(word.range.count) { max($0, $1.unicodeScalars.count) }
        }
        return old.count - max(new.count, spoken, Self.spokenLength(new)) <= 4
    }

    private static let punctuation = Set("、。？！?!,.".unicodeScalars)

    private static func hasInnerPunctuation(_ text: ArraySlice<Unicode.Scalar>) -> Bool {
        guard text.count >= 3 else { return false }
        func isDigit(_ index: Int) -> Bool { (0x30...0x39).contains(text[index].value) }
        return (text.startIndex + 1..<text.endIndex - 1).contains { index in
            guard punctuation.contains(text[index]) else { return false }
            // 3.14 や 1,000 は文の切れ目ではない
            return !((text[index] == ".".scalar || text[index] == ",".scalar) && isDigit(index - 1) && isDigit(index + 1))
        }
    }

    /// 声に出した時の、おおよその長さ
    private static func spokenLength(_ text: ArraySlice<Unicode.Scalar>) -> Int {
        text.reduce(0) { sum, scalar in
            switch scalar.value {
            case 0x41...0x5A, 0x61...0x7A, 0xFF21...0xFF3A, 0xFF41...0xFF5A: sum + 3
            case 0x3400...0x9FFF, 0x3005: sum + 2
            default: sum + 1
            }
        }
    }

    // MARK: 文字

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }

    /// かなだけの言葉をカタカナにする。漢字などが混ざるものは、そのまま返す。
    private static func katakana(_ text: String) -> String {
        guard text.unicodeScalars.allSatisfy({ (0x3040...0x30FF).contains($0.value) }) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            (0x3041...0x3096).contains(scalar.value) ? Unicode.Scalar(scalar.value + 0x60) ?? scalar : scalar
        }))
    }
}

/// 用語を文字起こしの中から探す時の形
struct HaasWordForm: Sendable {
    let scalars: [Unicode.Scalar]
    let written: String
    /// 間に空白が入っていてもよい場所
    private let gaps: Set<Int>

    init(_ spelling: String, written: String) {
        var scalars: [Unicode.Scalar] = [], gaps: Set<Int> = []
        for scalar in spelling.unicodeScalars {
            if scalar.properties.isWhitespace {
                if !scalars.isEmpty { gaps.insert(scalars.count) }
                continue
            }
            let folded = Self.fold(scalar)
            // 英字と漢字などの境目には、空白が入ることがある
            if let last = scalars.last, Self.script(last) != Self.script(folded) { gaps.insert(scalars.count) }
            scalars.append(folded)
        }
        self.scalars = scalars
        self.gaps = gaps
        self.written = written
    }

    /// text の index からこの形が始まっていれば、その終わり。英字とカタカナは、もっと長い言葉の一部なら別の言葉とみなす。
    func end(in text: [Unicode.Scalar], from index: Int) -> Int? {
        if index > 0 {
            if Self.script(scalars[0]) == .latin, Self.script(text[index - 1]) == .latin { return nil }
            if Self.isKatakana(scalars[0]), Self.endsInKatakana(text, before: index) { return nil }
        }
        var place = index
        for (number, scalar) in scalars.enumerated() {
            if gaps.contains(number) {
                while place < text.count, text[place].properties.isWhitespace { place += 1 }
            }
            guard place < text.count, text[place] == scalar else { return nil }
            place += 1
        }
        guard place < text.count else { return place }
        if let last = scalars.last, Self.script(last) == .latin, Self.script(text[place]) == .latin { return nil }
        if Self.endsInKatakana(text, before: place), Self.isKatakana(text[place]) || text[place] == "ー".scalar { return nil }
        return place
    }

    private enum Script: Equatable {
        case latin, digit, kana, kanji
        case other(Unicode.Scalar)
    }

    private static func script(_ scalar: Unicode.Scalar) -> Script {
        switch scalar.value {
        case 0x41...0x5A, 0x61...0x7A: .latin
        case 0x30...0x39: .digit
        case 0x3040...0x30FF: .kana
        case 0x3400...0x9FFF, 0x3005: .kanji
        default: .other(scalar)
        }
    }

    /// 漢字、カタカナ、英字が、それぞれ続いている所
    static func runs(of text: [Unicode.Scalar]) -> [Range<Int>] {
        func kind(_ scalar: Unicode.Scalar) -> Int {
            switch fold(scalar).value {
            case 0x61...0x7A: 1
            case 0x30A1...0x30FC: 2
            case 0x3400...0x9FFF, 0x3005: 3
            default: 0
            }
        }
        var runs: [Range<Int>] = [], last = 0
        for (index, scalar) in text.enumerated() {
            let new = kind(scalar)
            if new != 0 {
                if new == last { runs[runs.count - 1] = runs[runs.count - 1].lowerBound..<index + 1 } else { runs.append(index..<index + 1) }
            }
            last = new
        }
        return runs
    }

    private static func isKatakana(_ scalar: Unicode.Scalar) -> Bool { (0x30A1...0x30FA).contains(scalar.value) }

    /// index のすぐ前が、カタカナの言葉の途中か（伸ばす棒は、その前の文字で決める）
    private static func endsInKatakana(_ text: [Unicode.Scalar], before index: Int) -> Bool {
        text[..<index].last { $0 != "ー".scalar }.map(isKatakana) ?? false
    }

    /// 比べる時の文字（半角の小文字にする。ひらがなとカタカナは区別する）
    static func fold(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        if scalar.value == 0x3000 { return " ".scalar }
        let narrow = (0xFF01...0xFF5E).contains(scalar.value) ? Unicode.Scalar(scalar.value - 0xFEE0) ?? scalar : scalar
        let lower = narrow.properties.lowercaseMapping.unicodeScalars
        return lower.count == 1 ? lower.first ?? narrow : narrow
    }
}

/// 2 つの文の違い。Python の difflib.SequenceMatcher と同じ手順で求める。
public struct HaasDifference {
    public enum Kind { case same, replace, insert, delete }

    struct Edit {
        var kind: Kind
        var old: Range<Int>
        var new: Range<Int>
    }

    let edits: [Edit]

    init(_ old: [Unicode.Scalar], _ new: [Unicode.Scalar]) {
        var places: [Unicode.Scalar: [Int]] = [:]
        for (index, scalar) in new.enumerated() { places[scalar, default: []].append(index) }

        /// 範囲の中で、いちばん長く続けて同じ所
        func longest(_ old1: Range<Int>, _ new1: Range<Int>) -> (old: Int, new: Int, count: Int) {
            var best = (old: old1.lowerBound, new: new1.lowerBound, count: 0)
            var lengths: [Int: Int] = [:]
            for index in old1 {
                var following: [Int: Int] = [:]
                for place in places[old[index]] ?? [] where new1.contains(place) {
                    let count = (lengths[place - 1] ?? 0) + 1
                    following[place] = count
                    if count > best.count { best = (index - count + 1, place - count + 1, count) }
                }
                lengths = following
            }
            return best
        }

        var waiting = [(old.indices, new.indices)], blocks: [(old: Int, new: Int, count: Int)] = []
        while let (oldRange, newRange) = waiting.popLast() {
            let block = longest(oldRange, newRange)
            guard block.count > 0 else { continue }
            blocks.append(block)
            if oldRange.lowerBound < block.old, newRange.lowerBound < block.new {
                waiting.append((oldRange.lowerBound..<block.old, newRange.lowerBound..<block.new))
            }
            if block.old + block.count < oldRange.upperBound, block.new + block.count < newRange.upperBound {
                waiting.append((block.old + block.count..<oldRange.upperBound, block.new + block.count..<newRange.upperBound))
            }
        }
        blocks.sort { $0.old < $1.old }
        blocks.append((old.count, new.count, 0))

        var edits: [Edit] = [], oldEnd = 0, newEnd = 0
        for block in blocks {
            let before = (oldEnd..<block.old, newEnd..<block.new)
            if !before.0.isEmpty || !before.1.isEmpty {
                edits.append(Edit(kind: before.0.isEmpty ? .insert : before.1.isEmpty ? .delete : .replace, old: before.0, new: before.1))
            }
            (oldEnd, newEnd) = (block.old + block.count, block.new + block.count)
            guard block.count > 0 else { continue }
            if before.0.isEmpty, before.1.isEmpty, let last = edits.last, last.kind == .same {
                edits[edits.count - 1] = Edit(kind: .same, old: last.old.lowerBound..<oldEnd, new: last.new.lowerBound..<newEnd)
            } else {
                edits.append(Edit(kind: .same, old: block.old..<oldEnd, new: block.new..<newEnd))
            }
        }
        self.edits = edits
    }
}
