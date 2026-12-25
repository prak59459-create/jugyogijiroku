import Foundation

/// 漢数字で書かれた日付やページなどを、算用数字に揃える（十二月二十五日 → 12月25日）。
/// 文字起こしのモデルは、同じ言い方でも漢数字で書いたり算用数字で書いたりする。宿題の期限は算用数字で探すので、先に揃えておく。
/// 「三角形」「一番大事」「五月雨」のように、数でないものや決まった言葉は直さない。
public enum KanjiNumber {
    private struct Run {
        var range: Range<String.Index>
        /// 読めないものや、直してはいけないものは nil
        var value: Int?
        var isReplaced = false
    }

    /// words の中の言葉に含まれる数は直さない
    public static func arabic(in text: String, except words: [String] = []) -> String {
        let fixed = words.filter { !$0.isEmpty }.flatMap { text.ranges(of: $0) }
        var runs = text.matches(of: #/[〇零一二三四五六七八九十百千万億]+/#).map { match in
            Run(range: match.range, value: fixed.contains { $0.overlaps(match.range) } ? nil : value(match.output))
        }
        // すぐ後の数を直すかどうかで決まるものがあるので、後ろから見る
        for index in runs.indices.reversed() {
            if isCount(index, runs, in: text) {
                runs[index].isReplaced = !isEither(index, runs, in: text)
            } else if index + 1 < runs.count, runs[index + 1].isReplaced, let value = runs[index].value {
                // 「二十四から二十六ページ」。「唯一、三ページ」の「一」は数ではない。
                let isWord = value < 10 && text[..<runs[index].range.lowerBound].last.map { String($0).contains(#/\p{Script=Han}/#) } == true
                runs[index].isReplaced = !isWord && ["から", "〜", "～", "、", "と", "・", "や"].contains(gap(before: index + 1, runs, in: text))
            }
        }
        var result = "", end = text.startIndex
        for run in runs where run.isReplaced {
            result += text[end..<run.range.lowerBound]
            result += arabic(run.value ?? 0)
            end = run.range.upperBound
        }
        return result + text[end...]
    }

    /// 前の漢数字との間の文字
    private static func gap(before index: Int, _ runs: [Run], in text: String) -> String {
        index == 0 ? "" : String(text[runs[index - 1].range.upperBound..<runs[index].range.lowerBound])
    }

    /// 「二、三ページ」は 2 か 3 なので、そのままにする。「三、四、五番」は並べて言っている。
    private static func isEither(_ index: Int, _ runs: [Run], in text: String) -> Bool {
        guard index > 0, let value = runs[index].value, value < 10, runs[index - 1].value == value - 1 else { return false }
        let mark = gap(before: index, runs, in: text)
        return ["、", "・"].contains(mark) && !(index > 1 && gap(before: index - 1, runs, in: text) == mark)
    }

    // MARK: 直すかどうか

    private static func isCount(_ index: Int, _ runs: [Run], in text: String) -> Bool {
        guard let value = runs[index].value else { return false }
        let range = runs[index].range
        let before = text[..<range.lowerBound], after = text[range.upperBound...]
        func follows(_ endings: [String]) -> Bool { endings.contains { before.hasSuffix($0) } }
        /// 数や番号のすぐ後
        func followsNumber(_ label: String) -> Bool { before.hasSuffix(label) && before.dropLast(label.count).last?.isNumber == true }

        // 数十人、何百年
        if follows(["数", "何", "幾"]) { return false }
        // 三分の二。「二万五千分の一」は、まとめてそのままにする。
        if after.prefixMatch(of: #/分の[0-9〇一二三四五六七八九十百千]/#) != nil { return value < 10_000 }
        if index > 0, gap(before: index, runs, in: text) == "分の" { return (runs[index - 1].value ?? .max) < 10_000 }
        if followsNumber("分の") { return true }
        // 第一章
        if follows(["第"]), after.prefixMatch(of: #/[章節回問巻号部週課]/#) != nil { return true }
        // 「百」と「千」だけの数は、言葉の一部であることが多い（千歳、千本桜、百年の計）
        if ["百", "千"].contains(String(text[range])) { return after.prefixMatch(of: single) != nil }

        // 七月一日、三年一組、九時十分
        let isContinued = [("年", "月"), ("年", "組"), ("年", "班"), ("月", "日"), ("日", "時"), ("時", "分"), ("分", "秒")]
            .contains { followsNumber($0.0) && after.hasPrefix($0.1) }
        guard let unit = isContinued ? after.prefix(1) : counter(in: after, for: value) else { return false }
        let rest = after[unit.endIndex...]
        switch String(unit) {
        case "月" where value > 12, "日" where value > 31: return false
        // 従三位
        case "位" where follows(["正", "従", "弐", "源"]): return false
        default: break
        }
        // 百年戦争、二月革命
        if rest.prefixMatch(of: #/戦争|革命|事件|運動|王政|政変|合戦|の(?:変|乱|役|政変)/#) != nil { return false }
        // 「三位一体」「十人十色」のように、直さない数がすぐ後に続くのは、決まった言葉
        if index + 1 < runs.count, runs[index + 1].range.lowerBound == rest.startIndex { return runs[index + 1].isReplaced }
        return true
    }

    // 直す時の数え方。小さい数に付いた時は「一番大事」「三人」のように、数でないことや、漢字のままで読みやすいことが多いので、絞る。
    private static let small = #/ページ|頁|世紀|時間|時限|限目?(?![定界度らり])|日間|秒(?!速)|[かヶカヵケ]月|学期|学年|年(?:生|間|前|後|組|度)|(?:行|問|番|回|度|日|年|週|章|節|枚|個|本|冊|段落)目|月(?![曜雨蝿蠅晴闇女堂祭前後半余分]|人形|さん|ちゃん|ほど|以上|足らず)|分(?=間|前|後|休|ほど|くらい|ぐらい|ずつ|以内|以上|程度)|文?字(?=以内|以上|程度|ほど|くらい|ぐらい|ずつ)/#
    /// 2 から
    private static let several = #/年|月(?![曜雨蝿蠅晴闇女堂祭]|人形|さん|ちゃん)|日(?![曜月本市町酔坊天])|時(?![代期点計速空差雨])|番(?![煎叟])|問(?!題)|章|節(?![気句])|組(?![織合曲みん])|班|点(?![線字滴在検数火灯])|位(?![置相階田堂])/#
    /// 10 から
    private static let many = #/人|名(?!山)|個|本|枚|冊|回|円|倍|度|歳|才|種類|週|[かヶカヵケ]国|パーセント|[%％]|メートル|センチ|ミリ|キロ|グラム|リットル|フィート|マイル|行|語|巻|号|都道府県/#
    /// 11 から。「十分に」「十字架」は数ではない。
    private static let more = #/分(?![率野類別割離担解数母子布析岐丈裂])|文?字(?![架軍路型形])/#
    /// 「百」と「千」だけの数
    private static let single = #/人(?!一首|町)|円|点|倍|回|ページ|パーセント|[%％]|メートル|センチ|ミリ|キロ|グラム|リットル|フィート|マイル|年(?:間|前|後|以上|ぶり)|[枚番]目/#

    /// value の後に続く、直す時の数え方
    private static func counter(in text: Substring, for value: Int) -> Substring? {
        for (least, pattern) in [(1, small), (2, several), (10, many), (11, more)] where value >= least {
            if let match = text.prefixMatch(of: pattern) { return match.output }
        }
        return nil
    }

    // MARK: 読み書き

    private static func digit(_ character: Character) -> Int? {
        character == Character("零") ? 0 : Array("〇一二三四五六七八九").firstIndex(of: character)
    }

    /// 「二十四」「一七六七」「三万五千」を読む。「二三日」のように、いくつか決まらないものは nil。
    public static func value(_ text: Substring) -> Int? {
        let digits = text.compactMap(digit)
        if digits.count == text.count {
            if digits.count == 1 { return digits[0] == 0 ? nil : digits[0] }
            guard digits[0] > 0, digits.count > 2 || digits[1] == 0, digits.count < 9 else { return nil }
            return digits.reduce(0) { $0 * 10 + $1 }
        }
        var total = 0, group = 0, last: Int?
        // 位は大きい順に並ぶ
        var place = 10_000, block = 1_000_000_000_000
        for character in text {
            if let next = digit(character) {
                guard last == nil, next > 0 else { return nil }
                last = next
            } else if let index = Array("十百千").firstIndex(of: character) {
                let size = [10, 100, 1_000][index]
                guard size < place else { return nil }
                group += (last ?? 1) * size
                (place, last) = (size, nil)
            } else {
                let size = character == Character("万") ? 10_000 : 100_000_000
                group += last ?? 0
                guard size < block, group > 0 else { return nil }
                total += group * size
                (block, group, place, last) = (size, 0, 10_000, nil)
            }
        }
        return total + group + (last ?? 0)
    }

    /// 大きな数は「3億5000万」のように書く
    private static func arabic(_ value: Int) -> String {
        [(100_000_000, "億"), (10_000, "万"), (1, "")].map { size, name in
            let part = value / size % 10_000
            return part == 0 ? "" : "\(part)\(name)"
        }.joined()
    }
}
