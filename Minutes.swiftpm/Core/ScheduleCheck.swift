import Foundation

/// AI が書いた宿題とテスト範囲を、先生が日付を言った所と照らし合わせて直す。
/// 小さいモデルは、宿題を1つ飛ばしたり、別の宿題の期限を付けたり、テストを宿題に入れたりすることがある。
public enum ScheduleCheck {
    /// 日付を言った所
    public struct Notice: Equatable {
        public var text: String
        public var day: Day
        /// 録音の先頭からの秒数
        public var time: Double
        /// やってくることや出すことを頼んでいる
        public var asks: Bool
        var isExam: Bool

        public init(text: String, day: Day, time: Double, asks: Bool, isExam: Bool) {
            self.text = text
            self.day = day
            self.time = time
            self.asks = asks
            self.isExam = isExam
        }
    }

    public static func correct(_ body: String, passages: [PromptBuilder.Passage], on lessonDay: Day) -> String {
        var sections = MinutesText.sections(of: body)
        guard let homeworkIndex = sections.firstIndex(where: { $0.heading == SubjectTemplate.homework }),
              let examIndex = sections.firstIndex(where: { $0.heading == SubjectTemplate.exam }) else { return body }
        let notices = ScheduleCheck.notices(in: passages)
        let speech = passages.map { $0.text.folding(options: .widthInsensitive, locale: nil) }

        /// 文字起こしに出てこない日付は、AI が作った日付
        func isSaid(_ day: Day) -> Bool {
            notices.contains { $0.day == day }
                || speech.contains { $0.range(of: "(?<![0-9])\(day.day)日", options: .regularExpression) != nil }
        }
        func suitsExam(_ day: Day) -> Bool {
            let same = notices.filter { $0.day == day }
            return same.isEmpty ? isSaid(day) : same.contains { $0.isExam || !$0.asks }
        }

        var homework: [String] = []
        var exams = sections[examIndex].lines.filter { $0 != none }
        var written: [HomeworkExtractor.Item] = []
        for line in sections[homeworkIndex].lines where line != none {
            guard var item = HomeworkExtractor.item(line) else {
                homework.append(line)
                continue
            }
            // 小さいモデルは、前の宿題を集める日を、別の宿題として書くことがある
            if let last = written.last, HomeworkExtractor.isOnlyDeadline(item.text), item.due == nil || item.due == last.due { continue }
            let source = notice(about: item, in: notices)
            let isExam = source.map { $0.isExam && !$0.asks } ?? (item.text.contains(#/^.{0,8}(?:テスト|試験)/#) && !isRequest(item.text))
            if isExam {
                let isListed = exams.contains { exam in
                    item.due.map { exam.contains($0.description) } ?? (likeness(exam, item.text) >= 0.5)
                }
                if !isListed {
                    // 「宿題はありません。小テストをします。」と、1行に続けて書くことがある
                    let text = item.text.replacing(#/^(?:(?:今日|今回|本日)は、?)?宿題は(?:特に)?(?:ありません|なし|ないです)[。、]?\s*/#, with: "")
                    let date = item.due.map { text.contains($0.description) ? "" : "（\($0)）" } ?? ""
                    exams.append("- \(text)\(date)\(marks(NoteLine(line).times))")
                }
                continue
            }
            let due = source?.day ?? item.due.flatMap { isSaid($0) ? $0 : nil }
            if due == item.due {
                homework.append(line)
            } else {
                let times = NoteLine(line).times
                homework.append(homeworkLine(item.text, due: due, times: times.isEmpty ? [source?.time].compactMap { $0 } : times))
            }
            item.due = due
            written.append(item)
        }
        let upcoming = ScheduleCheck.upcoming(notices, from: lessonDay)
        // AI が飛ばした宿題
        for notice in upcoming where notice.asks {
            if written.contains(where: { $0.due == notice.day && likeness($0.text, notice.text) >= 0.2 }) { continue }
            homework.append(homeworkLine(notice.text, due: notice.day, times: [notice.time]))
            written.append(HomeworkExtractor.Item(text: notice.text, due: notice.day, done: false))
        }

        exams = exams.map { exam in
            var exam = exam
            for match in exam.matches(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}/#) {
                guard let day = Day(String(match.output)), !suitsExam(day) else { continue }
                for text in ["（\(day)）", "(\(day))", "\(day)"] { exam = exam.replacingOccurrences(of: text, with: "") }
            }
            return exam
        }
        // AI が飛ばしたテスト
        for notice in upcoming where !notice.asks {
            if exams.contains(where: { $0.contains(notice.day.description) }) { continue }
            exams.append("- \(notice.text)（\(notice.day)）\(marks([notice.time]))")
        }

        sections[homeworkIndex].lines = homework.isEmpty ? [none] : homework
        sections[examIndex].lines = exams.isEmpty ? [none] : exams
        return MinutesText.body(from: sections)
    }

    private static let none = "なし"

    private static func homeworkLine(_ text: String, due: Day?, times: [Double]) -> String {
        "- [ ] \(text)（期限: \(due?.description ?? "不明")）\(marks(times))"
    }

    private static func marks(_ times: [Double]) -> String { times.map { "[\(Clock.text($0))]" }.joined() }

    // MARK: 日付を言った所

    /// これからの宿題とテストだけを残す。歴史の日付や、済んだテストを外す。
    public static func upcoming(_ notices: [Notice], from day: Day) -> [Notice] {
        notices.filter { notice in
            let days = day.days(until: notice.day)
            return notice.asks ? (0...60).contains(days) : notice.isExam && (0...180).contains(days)
        }
    }

    static func notices(in passages: [PromptBuilder.Passage]) -> [Notice] {
        let date = #/（([0-9]{4}-[0-9]{2}-[0-9]{2})）/#
        let sentences: [(time: Double, text: String)] = passages.flatMap { passage in
            passage.text.replacing("★", with: "").matches(of: #/[^。？！?!]+[。？！?!]*/#).map { (time: passage.start, text: String($0.output)) }
        }
        var notices: [Notice] = []
        for (index, sentence) in sentences.enumerated() {
            for match in sentence.text.matches(of: date) {
                guard let day = Day(String(match.output.1)) else { continue }
                var text = sentence.text.replacing(date, with: "")
                var time = sentence.time
                if index > 0 {
                    // 「これは次の授業までです」のように、前の文がないと何の話か分からないもの
                    let previous = sentences[index - 1]
                    let pointsBack = text.contains(#/^(?:(?:はい|じゃあ|で|あの)、)?(?:これ|それ[はをも]|期限|締|提出|日にち|日付|日程)/#)
                    let isShort = text.count < 16 && !mentionsExam(text) && !isRequest(text) && !previous.text.contains(date)
                    if pointsBack || isShort {
                        text = previous.text.replacing(date, with: "") + text
                        time = previous.time
                    }
                }
                let isExam = mentionsExam(text)
                // 「宿題です。ワークの38ページ、次の授業まで。」のように、頼む言葉がないもの
                let followsHomework = !isExam && text.contains("まで") && sentences[max(0, index - 3)..<index].contains { isAboutHomework($0.text) }
                let asks = isRequest(text) || followsHomework
                if isExam, !asks, !text.contains(#/範囲|ページ/#) {
                    // 範囲は、すぐ後か、すぐ前の文で言う
                    if index + 1 < sentences.count, sentences[index + 1].text.contains(#/範囲|ページ/#) {
                        text += sentences[index + 1].text.replacing(date, with: "")
                    } else if index > 0, sentences[index - 1].text.contains(#/範囲|ページ/#), !isRequest(sentences[index - 1].text) {
                        text = sentences[index - 1].text.replacing(date, with: "") + text
                    }
                }
                text = text.replacing(#/^\s*(?:(?:はい|で)、|(?:それから|それと|あと|じゃあ|では|えーと|えっと)、?)+/#, with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: " 　。、\t"))
                notices.append(Notice(text: text, day: day, time: time, asks: asks, isExam: isExam))
            }
        }
        return notices
    }

    private static func mentionsExam(_ text: String) -> Bool { text.contains(#/テスト|試験/#) }

    /// 「宿題はありません」は数えない
    private static func isAboutHomework(_ text: String) -> Bool {
        text.contains(#/(?:宿題|課題)(?![はがも]?(?:あり?ません|な[いしく]|お?休み))/#)
    }

    private static func isRequest(_ text: String) -> Bool {
        if isAboutHomework(text) || text.contains("提出") { return true }
        // 「民衆は武器を集めて…しました」のような話は、頼んでいるのではない
        return text.contains(#/集め|出して|渡して|直し|[てで](?:きて|くる|おいて|おく|おき)/#) && !text.contains(#/ました[。\s]*$/#)
    }

    // MARK: 照らし合わせ

    private static func notice(about item: HomeworkExtractor.Item, in notices: [Notice]) -> Notice? {
        let scored = notices.map { (notice: $0, score: likeness(item.text, $0.text)) }
        let sameDay = scored.filter { $0.notice.day == item.due && $0.score >= 0.3 }
        let candidates = sameDay.isEmpty ? scored.filter { $0.score >= 0.5 } : sameDay
        return candidates.max { $0.score < $1.score }?.notice
    }

    /// 2文字ずつに区切り、短いほうの何割が長いほうにもあるか
    static func likeness(_ a: String, _ b: String) -> Double {
        let first = pairs(a), second = pairs(b)
        let count = min(first.count, second.count)
        return count == 0 ? 0 : Double(first.intersection(second).count) / Double(count)
    }

    private static func pairs(_ text: String) -> Set<String> {
        let letters = text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
        return Set(zip(letters, letters.dropFirst()).map { "\($0)\($1)" })
    }
}
