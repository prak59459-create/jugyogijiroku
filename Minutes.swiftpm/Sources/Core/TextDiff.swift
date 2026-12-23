import Foundation

/// 2 つの文の、違う所
enum TextDiff {
    struct Change: Equatable, Sendable {
        var old: String
        var new: String
        /// 元の文と新しい文の中の場所（文字の番号）
        var place: Range<Int>
        var newPlace: Range<Int>
    }

    /// 同じ文字が多く残るように比べ、違う所を前から順に返す
    static func changes(from old: String, to new: String) -> [Change] {
        let a = Array(old), b = Array(new)
        guard a != b else { return [] }
        // 長すぎる文は、全体を 1 つの違いとする
        guard a.count * b.count <= 250_000 else { return [Change(old: old, new: new, place: 0..<a.count, newPlace: 0..<b.count)] }
        let table = common(a, b)
        var changes: [Change] = [], i = 0, j = 0, start: (Int, Int)?
        func close() {
            if let (first, second) = start, first < i || second < j {
                changes.append(Change(old: String(a[first..<i]), new: String(b[second..<j]), place: first..<i, newPlace: second..<j))
            }
            start = nil
        }
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] {
                close()
                i += 1
                j += 1
            } else {
                if start == nil { start = (i, j) }
                if j < b.count, i == a.count || table[i][j + 1] >= table[i + 1][j] { j += 1 } else { i += 1 }
            }
        }
        close()
        return changes
    }

    /// 0 から 1。同じ文なら 1。
    static func similarity(_ old: String, _ new: String) -> Double {
        let a = Array(old), b = Array(new)
        guard !a.isEmpty || !b.isEmpty else { return 1 }
        guard a.count * b.count <= 250_000 else { return old == new ? 1 : 0 }
        return Double(2 * common(a, b)[0][0]) / Double(a.count + b.count)
    }

    /// table[i][j] は、a の i 番目から後ろと、b の j 番目から後ろに共通する、いちばん長い並びの長さ
    private static func common(_ a: [Character], _ b: [Character]) -> [[Int]] {
        var table = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        return table
    }
}

/// 文字の種類
enum Letters {
    static func value(_ character: Character) -> UInt32 { character.unicodeScalars.first?.value ?? 0 }

    static func isHiragana(_ character: Character) -> Bool { (0x3041...0x309F).contains(value(character)) }

    /// 「ー」と「・」も含む
    static func isKatakana(_ character: Character) -> Bool {
        let code = value(character)
        return (0x30A0...0x30FF).contains(code) || (0xFF66...0xFF9F).contains(code)
    }

    static func isKanji(_ character: Character) -> Bool {
        let code = value(character)
        return (0x4E00...0x9FFF).contains(code) || (0x3400...0x4DBF).contains(code) || (0xF900...0xFAFF).contains(code) || code == 0x3005 || code == 0x3006
    }

    /// 英字と数字。全角も含む。
    static func isLatin(_ character: Character) -> Bool {
        let code = value(character)
        if character.isASCII { return character.isLetter || character.isNumber }
        return (0xFF10...0xFF19).contains(code) || (0xFF21...0xFF3A).contains(code) || (0xFF41...0xFF5A).contains(code)
    }

    /// 用語に使う文字（漢字、カタカナ、英字、数字）
    static func isTerm(_ character: Character) -> Bool { isKanji(character) || isKatakana(character) || isLatin(character) }

    /// 漢字、カタカナ、英字が続く所。ひらがなや記号で切る。
    static func runs(of text: String) -> [String] {
        var runs: [String] = [], current = ""
        for character in text {
            if isTerm(character) {
                current.append(character)
            } else if !current.isEmpty {
                runs.append(current)
                current = ""
            }
        }
        if !current.isEmpty { runs.append(current) }
        // 「・」や「ー」だけで始まったり終わったりしないようにする
        return runs.map { run in
            String(run.drop { value($0) == 0x30FB }.reversed().drop { value($0) == 0x30FB }.reversed())
        }.filter { !$0.isEmpty }
    }
}
