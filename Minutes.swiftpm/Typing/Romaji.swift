/// ローマ字をかなにする
enum Romaji {
    /// かなにできた分と、まだ途中のローマ字
    static func convert(_ text: String) -> (kana: String, rest: String) {
        var kana = "", rest = Substring(text)
        while let first = rest.first {
            if let (value, count) = match(rest) {
                kana += value
                rest = rest.dropFirst(count)
            } else if isUnfinished(rest) {
                break
            } else {
                // かなにならない字は、そのまま残す
                kana.append(first)
                rest = rest.dropFirst()
            }
        }
        return (kana, String(rest))
    }

    /// 打ち終わった時の形。最後の n は「ん」にする。
    static func finished(_ rest: String) -> String { rest == "n" ? "ん" : rest }

    private static let longest = 4

    private static func match(_ text: Substring) -> (String, Int)? {
        for count in stride(from: min(longest, text.count), through: 1, by: -1) {
            if let value = table[String(text.prefix(count))] { return (value, count) }
        }
        guard text.count > 1, let first = text.first, let second = text.dropFirst().first else { return nil }
        // kk は「っ」と k。n の後に続きようのない字が来たら「ん」。
        if first == second, "bcdfghjklmpqrstvxyz".contains(first) { return ("っ", 1) }
        if first == Character("n"), !"aiueoyn'".contains(second) { return ("ん", 1) }
        if first == Character("t"), second == Character("c") { return ("っ", 1) }
        return nil
    }

    private static func isUnfinished(_ text: Substring) -> Bool { beginnings.contains(String(text)) }

    private static let table: [String: String] = {
        var table: [String: String] = [
            "a": "あ", "i": "い", "u": "う", "e": "え", "o": "お", "nn": "ん", "n'": "ん", "xn": "ん",
            "-": "ー", ",": "、", ".": "。", "?": "？", "!": "！", "[": "「", "]": "」", "(": "（", ")": "）", "/": "・", "~": "〜",
            "shi": "し", "chi": "ち", "tsu": "つ", "fu": "ふ", "ji": "じ", "tsa": "つぁ", "tsi": "つぃ", "tse": "つぇ", "tso": "つぉ",
            "ltu": "っ", "xtu": "っ", "ltsu": "っ", "xtsu": "っ", "lwa": "ゎ", "xwa": "ゎ", "lka": "ゕ", "xka": "ゕ", "lke": "ゖ", "xke": "ゖ",
            "she": "しぇ", "che": "ちぇ", "je": "じぇ", "wi": "うぃ", "we": "うぇ", "wu": "う", "whi": "うぃ", "whe": "うぇ", "who": "うぉ", "wha": "うぁ",
            "ye": "いぇ", "yi": "い", "va": "ゔぁ", "vi": "ゔぃ", "vu": "ゔ", "ve": "ゔぇ", "vo": "ゔぉ", "vyu": "ゔゅ",
            "fa": "ふぁ", "fi": "ふぃ", "fe": "ふぇ", "fo": "ふぉ", "fya": "ふゃ", "fyu": "ふゅ", "fyo": "ふょ",
            "tha": "てゃ", "thi": "てぃ", "thu": "てゅ", "the": "てぇ", "tho": "てょ", "dha": "でゃ", "dhi": "でぃ", "dhu": "でゅ", "dhe": "でぇ", "dho": "でょ",
            "twu": "とぅ", "dwu": "どぅ", "zh": "←", "zj": "↓", "zk": "↑", "zl": "→", "qa": "くぁ", "qi": "くぃ", "qu": "く", "qe": "くぇ", "qo": "くぉ", "kwa": "くぁ", "gwa": "ぐぁ",
            "ca": "か", "ci": "し", "cu": "く", "ce": "せ", "co": "こ",
        ]
        func add(_ consonant: String, _ row: String) {
            for (vowel, kana) in zip("aiueo", row) where table["\(consonant)\(vowel)"] == nil { table["\(consonant)\(vowel)"] = String(kana) }
        }
        let rows = [
            ("k", "かきくけこ"), ("s", "さしすせそ"), ("t", "たちつてと"), ("n", "なにぬねの"), ("h", "はひふへほ"), ("m", "まみむめも"),
            ("r", "らりるれろ"), ("g", "がぎぐげご"), ("z", "ざじずぜぞ"), ("d", "だぢづでど"), ("b", "ばびぶべぼ"), ("p", "ぱぴぷぺぽ"),
            ("l", "ぁぃぅぇぉ"), ("x", "ぁぃぅぇぉ"),
        ]
        for (consonant, row) in rows { add(consonant, row) }
        table["ya"] = "や"
        table["yu"] = "ゆ"
        table["yo"] = "よ"
        table["wa"] = "わ"
        table["wo"] = "を"
        // きゃ・きゅ・きょ など
        let contracted = [
            ("ky", "き"), ("sy", "し"), ("sh", "し"), ("ty", "ち"), ("ch", "ち"), ("cy", "ち"), ("ny", "に"), ("hy", "ひ"), ("my", "み"), ("ry", "り"),
            ("gy", "ぎ"), ("zy", "じ"), ("jy", "じ"), ("j", "じ"), ("dy", "ぢ"), ("by", "び"), ("py", "ぴ"), ("ly", ""), ("xy", ""),
        ]
        for (consonant, first) in contracted {
            for (vowel, small) in [("a", "ゃ"), ("i", "ぃ"), ("u", "ゅ"), ("e", "ぇ"), ("o", "ょ")] where table[consonant + vowel] == nil {
                table[consonant + vowel] = first + small
            }
        }
        return table
    }()

    private static let beginnings: Set<String> = {
        var found: Set<String> = []
        for key in table.keys {
            for count in 1..<max(2, key.count) where count < key.count { found.insert(String(key.prefix(count))) }
        }
        return found
    }()
}
