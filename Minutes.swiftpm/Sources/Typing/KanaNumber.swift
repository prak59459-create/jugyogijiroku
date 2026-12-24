/// かなで打った数を読む（さんじゅうご → 35）
enum KanaNumber {
    /// 位の前に来る読みと、数の終わりだけに来る読み
    private static let digits: [String: Int] = [
        "いち": 1, "いっ": 1, "に": 2, "さん": 3, "よん": 4, "ご": 5, "ろく": 6, "ろっ": 6, "なな": 7, "はち": 8, "はっ": 8, "きゅう": 9,
    ]
    private static let lastDigits: [String: Int] = ["し": 4, "しち": 7, "く": 9]
    private static let units: [String: Int] = [
        "じゅう": 10, "じゅっ": 10, "じっ": 10, "ひゃく": 100, "びゃく": 100, "ぴゃく": 100, "ひゃっ": 100, "びゃっ": 100, "ぴゃっ": 100,
        "せん": 1_000, "ぜん": 1_000,
    ]
    /// 前に数が付く時だけの読み（さんぜん、ろっぴゃく）
    private static let voiced: Set<String> = ["びゃく", "ぴゃく", "びゃっ", "ぴゃっ", "ぜん"]
    private static let groups: [String: Int] = ["まん": 10_000, "おく": 100_000_000]

    /// 読みの全体が数の時だけ、その値を返す。「せん」のように、ほかの語と紛らわしい 1 語は数と見ない。
    static func value(of reading: ArraySlice<Character>) -> Int? {
        var total = 0, group = 0, digit: Int?
        var unit = 10_000, isLast = false, count = 0
        var rest = reading
        while !rest.isEmpty {
            guard !isLast, let length = token(rest, digit: &digit, isLast: &isLast, group: &group, unit: &unit, total: &total) else { return nil }
            rest = rest.dropFirst(length)
            count += 1
        }
        guard count > 1 || group == 10 || group == 100 else { return nil }
        return total + group + (digit ?? 0)
    }

    /// 次の 1 語を読み、その長さを返す
    private static func token(
        _ rest: ArraySlice<Character>, digit: inout Int?, isLast: inout Bool, group: inout Int, unit: inout Int, total: inout Int
    ) -> Int? {
        for length in stride(from: min(3, rest.count), through: 1, by: -1) {
            let word = String(rest.prefix(length))
            if let value = units[word], value < unit, digit != nil || !voiced.contains(word) {
                group += (digit ?? 1) * value
                unit = value
                digit = nil
                return length
            }
            if let value = groups[word], total % (value * 10_000) == 0, group + (digit ?? 0) > 0 {
                total += (group + (digit ?? 0)) * value
                (group, unit, digit) = (0, 10_000, nil)
                return length
            }
            if digit == nil, let value = digits[word] {
                digit = value
                return length
            }
            // 「し」は「じゅうし」だけ。「せんし」などは別の語。
            if digit == nil, let value = lastDigits[word], unit == 10 {
                digit = value
                isLast = true
                return length
            }
        }
        return nil
    }

    /// きりのよい大きな数は「2万」のように書く
    static func arabic(_ value: Int) -> String {
        for (size, name) in [(100_000_000, "億"), (10_000, "万")] where value >= size && value % size == 0 { return "\(value / size)\(name)" }
        return "\(value)"
    }

    static func kanji(_ value: Int) -> String {
        let names = Array("〇一二三四五六七八九")
        var result = ""
        for (size, name) in [(100_000_000, "億"), (10_000, "万"), (1, "")] {
            let part = value / size % 10_000
            guard part > 0 else { continue }
            for (unit, name) in [(1_000, "千"), (100, "百"), (10, "十"), (1, "")] {
                let digit = part / unit % 10
                if digit > 1 || (digit == 1 && unit == 1) { result.append(names[digit]) }
                if digit > 0 { result += name }
            }
            result += name
        }
        return result
    }
}
