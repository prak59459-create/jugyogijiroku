import Foundation

/// 議事録の本文（Markdown）を見出しごとに扱う
public enum MinutesText {
    public struct Section: Equatable {
        /// 最初の見出しより前の部分は空
        public var heading: String
        public var lines: [String]

        public init(heading: String, lines: [String]) {
            self.heading = heading
            self.lines = lines
        }

        public var isEmpty: Bool { lines.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
    }

    public static func sections(of body: String) -> [Section] {
        var sections = [Section(heading: "", lines: [])]
        for line in body.splitLines {
            if let heading = heading(line) {
                sections.append(Section(heading: heading, lines: []))
            } else {
                sections[sections.count - 1].lines.append(line)
            }
        }
        if sections[0].isEmpty { sections.removeFirst() }
        return sections.map { section in
            var section = section
            while section.lines.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { section.lines.removeFirst() }
            while section.lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { section.lines.removeLast() }
            return section
        }
    }

    public static func body(from sections: [Section]) -> String {
        sections.map { section in
            let text = section.lines.joined(separator: "\n")
            guard !section.heading.isEmpty else { return text }
            return text.isEmpty ? "## \(section.heading)" : "## \(section.heading)\n\n\(text)"
        }.joined(separator: "\n\n")
    }

    /// [12:34] のような時刻を除いた文
    public static func withoutTimes(_ text: String) -> String { LineReader.withoutTimes(text) }

    // MARK: 自分のメモ

    public static func memo(in body: String) -> String {
        sections(of: body).first { $0.heading == SubjectTemplate.memo }?.lines.joined(separator: "\n") ?? ""
    }

    public static func settingMemo(_ memo: String, in body: String) -> String {
        var sections = MinutesText.sections(of: body).filter { $0.heading != SubjectTemplate.memo }
        let memo = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        if !memo.isEmpty {
            sections.append(Section(heading: SubjectTemplate.memo, lines: memo.components(separatedBy: "\n")))
        }
        return MinutesText.body(from: sections)
    }

    // MARK: AI の出力

    public struct Generated: Codable, Equatable {
        public var title: String
        public var body: String

        public init(title: String, body: String) {
            self.title = title
            self.body = body
        }
    }

    enum OutputError: Guided {
        case unfinished
        case empty

        var errorDescription: String? {
            switch self {
            case .unfinished: "AI の出力が途中で終わりました。"
            case .empty: "AI が議事録を書けませんでした。"
            }
        }

        var step: NextStep? { .again }
    }

    /// AI の出力を、決めた見出しと順番に揃える。
    public static func parse(_ output: String, headings: [String], subject: String) throws -> Generated {
        var text = output
        if let end = text.range(of: "</think>", options: .backwards) {
            text = String(text[end.upperBound...])
        } else if text.contains("<think>") {
            throw OutputError.unfinished
        }
        // 「### 要点」「### ## 要点」のように、見出しの記号を間違えることがある
        let names = headings + [SubjectTemplate.title]
        text = tidy(text).components(separatedBy: "\n").map { line -> String in
            guard let match = line.wholeMatch(of: #/(?:#{1,6}\s+)*#{2,6}\s+(.+)/#) else { return times(line) }
            let name = String(match.1)
            return names.contains { same($0, name) } ? "## \(name)" : line
        }.joined(separator: "\n")
        let parts = copies(in: text)
        let written = parts.map { copy in sections(of: copy.joined(separator: "\n")).filter { !$0.heading.isEmpty && !$0.isEmpty } }
        guard written.contains(where: { !$0.isEmpty }) else { throw OutputError.empty }

        /// 中身がある最初の1回分だけを使う
        func lines(for heading: String) -> [String] {
            let found = written.map { copy -> [String] in
                // 内容を書いた後に「なし」と付けることがある
                let lines = copy.filter { same($0.heading, heading) }.flatMap(\.lines).map(none).filter { $0 != "なし" }
                return removingRepeats(lines)
            }
            let lines = found.first { !$0.isEmpty } ?? ["なし"]
            if same(heading, SubjectTemplate.homework) {
                // 次の授業の内容を、宿題にも書くことがある
                let homework = lines.filter { !$0.contains(#/^\s*[-*]\s*(?:\[[ xX]\]\s*)?次回\s*[:：]/#) }.map(checkBox)
                return homework.isEmpty ? ["なし"] : homework
            }
            if same(heading, SubjectTemplate.questions) { return questions(lines.flatMap(questionAndAnswer)) }
            // 宿題に付ける四角を、ほかの見出しにも付けることがある
            return lines.map { $0.replacing(#/^(\s*)[-*]\s*\[[ xX]\]\s*/#) { "\($0.1)- " } }
        }
        var result = headings.map { Section(heading: $0, lines: lines(for: $0)) }
        // 頼んでいない見出しの内容も捨てず、補足の前に置く
        for section in written.joined() where ![SubjectTemplate.memo, SubjectTemplate.title].contains(section.heading) && !result.contains(where: { same($0.heading, section.heading) }) {
            let end = result.firstIndex { $0.heading == SubjectTemplate.supplement } ?? result.count
            result.insert(Section(heading: section.heading, lines: lines(for: section.heading)), at: end)
        }
        let titles = lines(for: SubjectTemplate.title) + parts.joined().filter { $0.hasPrefix("# ") }
        return Generated(title: title(from: titles, subject: subject) ?? "\(subject)の授業", body: body(from: result))
    }

    /// 数式を読める文字に直し、「3 つの x の値」のように、数字や 1 文字の記号と日本語の間に入った空白を詰める。
    /// 「just は」のような英単語の前後は、読みやすいので残す。
    public static func tidy(_ text: String) -> String {
        let characters = Array(PlainMath.convert(text))
        return String(characters.indices.filter { !isNeedlessSpace($0, in: characters) }.map { characters[$0] })
    }

    private static func isNeedlessSpace(_ index: Int, in characters: [Character]) -> Bool {
        guard characters[index] == Character(" "), index > 0, index + 1 < characters.count else { return false }
        /// next は、空白と反対側の隣
        func isShort(_ place: Int, next: Int) -> Bool {
            let character = characters[place]
            guard character.isASCII else { return false }
            if character.isNumber { return true }
            guard character.isLetter else { return false }
            guard characters.indices.contains(next) else { return true }
            // 「Q: 質問 A: 答え」「教科書 p.58」の区切りは残す
            return !(characters[next].isASCII && characters[next].isLetter) && !":：.".contains(characters[next])
        }
        return (isJapanese(characters[index - 1]) && isShort(index + 1, next: index + 2))
            || (isShort(index - 1, next: index - 2) && isJapanese(characters[index + 1]))
    }

    private static func isJapanese(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { 0x3041...0x30FF ~= $0.value || 0x3400...0x9FFF ~= $0.value }
    }

    /// 小さいモデルは、書き終えた後にもう一度書くことがある。
    /// 最初の見出しがまた出てきた所か、最後に書く「題名」の次の見出しで分ける。
    private static func copies(in text: String) -> [[String]] {
        var copies: [[String]] = [[]]
        var first: String?
        var headings: [String] = []
        for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") where !line.hasPrefix("```") && !line.hasPrefix("---") {
            // 「- - [ ] 宿題」「### ## 要点」のように、行頭の記号が重なることがある
            var line = line.replacing(#/^(\s*)[-*]\s+(?=[-*]\s)/#) { String($0.1) }.replacing(#/^(?:#+\s+)+(?=##\s)/#, with: "")
            // 「★」は大事な所を AI に伝える印。まねして、関係のない行にも付けることがある。
            line = line.replacing(#/\s*★(?:（[^）]{0,20}）)?\s*/#, with: " ").replacing(#/\s+$/#, with: "")
            if let heading = heading(line) {
                let isAfterTitle = headings.count > 3 && same(headings[headings.count - 1], SubjectTemplate.title)
                if isAfterTitle || first.map({ same(heading, $0) }) == true {
                    copies.append([])
                    headings = []
                }
                first = first ?? heading
                headings.append(heading)
            }
            copies[copies.count - 1].append(line)
        }
        return copies
    }

    /// 「- [ ] なし（期限: 不明）」「- 今日は宿題はありません。」「- 宿題なし」のような行を「なし」に揃える
    private static func none(_ line: String) -> String {
        let pattern = #/^\s*(?:[-*]\s*)*(?:\[[ xX]\]\s*)?(?:(?:今日|今回|本日)は、?)?(?:宿題は?)?(?:特に)?(?:なし|不明|ありません|ないです)[。\s]*(?:（[^）]*）)?[。\s]*$/#
        return line.contains(pattern) ? "なし" : line
    }

    /// 宿題の行の頭を「- [ ] 」に揃える。四角を忘れたり、「- [ワーク]（期限: …）」と書いたりすることがある。
    private static func checkBox(_ line: String) -> String {
        let line = line.replacing(#/^([-*])\s*\[([^\[\]]{2,})\](?=\s*(?:[（(]|$))/#) { "\($0.1) \($0.2)" }
        return line.replacing(#/^[-*]\s+(?!\[[ xX]\])/#, with: "- [ ] ")
    }

    /// 「- Q: 質問 A: 答え」のように続けて書かれた答えを、次の行に分ける
    private static func questionAndAnswer(_ line: String) -> [String] {
        if let match = line.wholeMatch(of: #/(\s*[-*]\s*Q[:：].+?)\s+A[:：]\s*(.+)/#) {
            return [String(match.1), "  - A: \(match.2)"]
        }
        return [line.replacing(#/^\s*(?:[-*]\s*)?A[:：]\s*/#, with: "  - A: ")]
    }

    /// 例文や先生の説明を、生徒の質問として書くことがある。質問の形をしていないものは、答えと一緒に外す。
    private static func questions(_ lines: [String]) -> [String] {
        var isQuestion = true
        let questions = lines.filter { line in
            if let match = line.wholeMatch(of: #/\s*[-*]\s*Q[:：]\s*(.+)/#) {
                isQuestion = asks(String(match.1))
            } else if !line.isEmpty, !line.hasPrefix(" ") {
                isQuestion = true
            }
            return isQuestion
        }
        return questions.isEmpty ? ["なし"] : questions
    }

    private static func asks(_ question: String) -> Bool {
        let text = NoteLine(question).text
        if text.contains(#/^「?先生\s*[:：]/#) || !text.contains(#/\p{Script=Hiragana}|\p{Script=Katakana}|\p{Script=Han}/#) { return false }
        if text.contains(#/[?？]|か(?:[。、」』）)\s]|$)|の[。」』）)]*$|違い|理由|意味|方法|なぜ|なんで|どう|どこ|いつ|誰|だれ|何/#) { return true }
        return !text.contains(#/(?:。|です|ます|ました|でした|ません|ください|ましょう|ですね|ますね)[」』）)]*$/#)
    }

    /// 「（10:00）」「(11:20, 12:25)」と書かれた時刻も [分:秒] に揃える
    private static func times(_ line: String) -> String {
        line.replacing(#/\s*[（(]\s*([0-9]{1,3}:[0-5][0-9](?:\s*[、,]\s*[0-9]{1,3}:[0-5][0-9])*)\s*[）)]/#) { match in
            match.1.split { "、, ".contains($0) }.map { "[\($0)]" }.joined()
        }
    }

    /// 題名の代わりに、科目名や日付を書いてくることがある。「今日習った内容: 光の性質」のように書くこともある。
    private static func title(from lines: [String], subject: String) -> String? {
        lines.lazy.map { line in
            line.replacing(#/\*\*|`/#, with: "")
                .replacing(#/^[\s#*・-]*(?:(?:今日|本日|今回|授業).{0,8}内容|題名|タイトル)\s*[:：]\s*/#, with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: " 　#*-・「」『』\"。"))
                .replacing(#/^今日の(?=.{4})/#, with: "")
        }.first {
            !$0.isEmpty && $0 != "なし" && !same($0, subject) && $0.count <= 40 && !$0.contains(#/[0-9]{4}-[0-9]{2}|時間目/#)
        }
    }

    /// 1回分を書き終えて、2回目を書き始めたかどうか
    public static func isStartingOver(_ output: String) -> Bool { copies(in: output).count > 1 }

    private static func heading(_ line: String) -> String? {
        line.hasPrefix("## ") ? line.dropFirst(3).trimmingCharacters(in: .whitespaces) : nil
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        func key(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
                .filter { $0.isLetter || $0.isNumber }
        }
        return key(a) == key(b)
    }

    /// 小さいモデルは同じ行を繰り返すことがある
    private static func removingRepeats(_ lines: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for line in lines {
            let key = line.trimmingCharacters(in: .whitespaces)
            if key.isEmpty {
                if result.last?.isEmpty == false { result.append("") }
            } else if seen.insert(key).inserted {
                result.append(line)
            }
        }
        while result.last?.isEmpty == true { result.removeLast() }
        return result
    }

    // MARK: AI が書いた行

    /// 自分の文と AI の文を分けるため、AI が書いた行を覚えておく時の形
    static func lineKeys(_ body: String) -> Set<String> {
        Set(body.components(separatedBy: "\n").map(lineKey).filter { !$0.isEmpty })
    }

    public static func lineKey(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespaces)
    }
}
