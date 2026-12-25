import Foundation
import MinutesEngine

/// 「先週の理科の宿題なに」のような問いに、手元の記録から答える。AI は使わない。
public enum QuickAnswer {
    public enum Kind: Equatable, Sendable {
        case homework, exam, belongings, lessons
    }

    public struct Question: Equatable, Sendable {
        public var subject: String?
        public var range: ClosedRange<Day>?
        public var kind: Kind
        /// 範囲の言い方（「先週」など）。範囲がなければ空。
        public var when = ""
        /// 「前回」「この前」
        public var latest = false
    }

    private static let weekdays: [(name: String, weekday: Int)] = [
        ("月曜", 2), ("火曜", 3), ("水曜", 4), ("木曜", 5), ("金曜", 6), ("土曜", 7), ("日曜", 1),
    ]

    public static func parse(_ text: String, subjects: [String], today: Day) -> Question {
        let subject = subjects.filter { text.contains($0) }.max { $0.count < $1.count }
            ?? subjects.first { $0.count > 2 && text.contains(String($0.prefix(2))) }
        let kind: Kind
        if text.contains(#/宿題|課題|提出|やること/#) {
            kind = .homework
        } else if text.contains(#/持ち物|持って|持参|用意/#) {
            kind = .belongings
        } else if text.contains(#/テスト|試験|小テ|範囲/#) {
            kind = .exam
        } else {
            kind = .lessons
        }
        var question = Question(subject: subject, kind: kind)
        question.latest = text.contains(#/前回|この前|最後/#)
        if let found = span(in: text, today: today, kind: kind) {
            question.range = found.range
            question.when = found.when
        }
        return question
    }

    /// 問いの中の日にち
    private static func span(in text: String, today: Day, kind: Kind) -> (range: ClosedRange<Day>, when: String)? {
        let monday = Timetable.monday(of: today)
        if let match = text.firstMatch(of: #/([0-9]{1,2})月([0-9]{1,2})日/#), let month = Int(match.1), let date = Int(match.2),
           var day = Day(String(format: "%04d-%02d-%02d", today.year, month, date)) {
            // 半年より先の日付は、去年のこと
            if today.days(until: day) > 180, let last = Day(String(format: "%04d-%02d-%02d", today.year - 1, month, date)) { day = last }
            return (day...day, day.label)
        }
        if let match = text.firstMatch(of: #/([0-9]+)日前/#), let count = Int(match.1) {
            let day = today.adding(-count)
            return (day...day, "\(count)日前")
        }
        // 「先週の月曜」「来週の金曜」「月曜」
        for (name, weekday) in weekdays where text.contains(name) {
            let offset = (weekday + 5) % 7
            if text.contains("先週") { return single(monday.adding(offset - 7), "先週の\(name)") }
            if text.contains("来週") { return single(monday.adding(offset + 7), "来週の\(name)") }
            // 持ち物や宿題は、次のその曜日。授業の内容は、この前のその曜日。
            var day = monday.adding(offset)
            if kind == .lessons || kind == .exam {
                if day > today { day = day.adding(-7) }
            } else if day <= today {
                day = day.adding(7)
            }
            return single(day, "\(day.label)")
        }
        let words: [(word: String, start: Day, end: Day)] = [
            ("おととい", today.adding(-2), today.adding(-2)), ("一昨日", today.adding(-2), today.adding(-2)),
            ("あさって", today.adding(2), today.adding(2)), ("明後日", today.adding(2), today.adding(2)),
            ("昨日", today.adding(-1), today.adding(-1)), ("きのう", today.adding(-1), today.adding(-1)),
            ("明日", today.adding(1), today.adding(1)), ("あした", today.adding(1), today.adding(1)),
            ("今日", today, today), ("きょう", today, today),
            ("先週", monday.adding(-7), monday.adding(-1)), ("今週", monday, monday.adding(6)), ("来週", monday.adding(7), monday.adding(13)),
        ]
        if let found = words.first(where: { text.contains($0.word) }) { return (found.start...found.end, found.word) }
        let first = Day(String(format: "%04d-%02d-01", today.year, today.month)) ?? today
        if text.contains("今月") {
            let count = Day.calendar.range(of: .day, in: .month, for: first.date)?.count ?? 30
            return (first...first.adding(count - 1), "今月")
        }
        if text.contains("先月") {
            let last = first.adding(-1)
            return (last.adding(1 - last.day)...last, "先月")
        }
        return nil
    }

    private static func single(_ day: Day, _ when: String) -> (range: ClosedRange<Day>, when: String) { (day...day, when) }

    public static func answer(_ question: Question, homework: [Homework], minutes: [Minutes], timetable: Timetable, today: Day) -> String {
        let lessons = minutes.filter { !MinutesDigest.isDigest($0.id) }
        switch question.kind {
        case .homework: return aboutHomework(question, homework, lessons)
        case .exam: return aboutExams(question, lessons, today)
        case .belongings: return aboutBelongings(question, lessons, timetable, today)
        case .lessons: return aboutLessons(question, lessons)
        }
    }

    /// 科目を言われていなければ、どの科目でもよい
    private static func isAbout(_ question: Question, _ subject: String) -> Bool { question.subject.map { $0 == subject } ?? true }
    private static func about(_ word: String?) -> String {
        guard let word, !word.isEmpty else { return "" }
        return word + "の"
    }

    private static func list(_ title: String, _ lines: [String]) -> String { title + "\n" + lines.joined(separator: "\n") }

    private static func aboutHomework(_ question: Question, _ homework: [Homework], _ lessons: [Minutes]) -> String {
        var dates: [String: Day] = [:]
        for lesson in lessons { dates[lesson.id] = lesson.date }
        var found = homework.filter { item in
            guard isAbout(question, item.subject) else { return false }
            guard let range = question.range else { return !item.done }
            if let id = item.minutesId, let given = dates[id], range.contains(given) { return true }
            guard let due = item.due else { return false }
            return range.contains(due)
        }
        found.sort { a, b in
            let first: Day = a.due ?? Day.distantFuture, second: Day = b.due ?? Day.distantFuture
            return first == second ? a.subject < b.subject : first < second
        }
        let target = about(question.when) + about(question.subject)
        guard !found.isEmpty else { return "\(target)宿題は見つかりませんでした。" }
        let lines = found.map { item -> String in
            var line = "・\(item.subject)：\(item.text)"
            if let due = item.due { line += "（\(due.label)まで）" }
            if item.done { line += "（終わった）" }
            return line
        }
        return list("\(target)宿題は\(found.count)件です。", lines)
    }

    private static func aboutExams(_ question: Question, _ lessons: [Minutes], _ today: Day) -> String {
        let topic = about(question.subject)
        var exams = ExamDates.upcoming(lessons, from: today).filter { isAbout(question, $0.subject) }
        if let range = question.range { exams = exams.filter { range.contains($0.day) } }
        if !exams.isEmpty {
            let lines = exams.map { exam -> String in
                let days = today.days(until: exam.day)
                let left: String = days == 0 ? "今日" : "あと\(days)日"
                return "・\(exam.subject)：\(exam.day.label)（\(left)）\(exam.text)"
            }
            return list("\(topic)テストは\(exams.count)件です。", lines)
        }
        // 日付がなくても、範囲が書かれていれば出す
        var written: [String] = []
        for item in lessons.filter({ isAbout(question, $0.subject) }).sorted(by: { $0.date > $1.date }) {
            let lines = points(of: item, under: SubjectTemplate.exam)
            if !lines.isEmpty { written.append("・\(item.subject)（\(item.date.label)の授業）：" + lines.joined(separator: "、")) }
        }
        guard !written.isEmpty else { return "\(topic)テストのことは、議事録に書かれていませんでした。" }
        return list("\(topic)テスト範囲が書かれた授業です。", Array(written.prefix(3)))
    }

    private static func aboutBelongings(_ question: Question, _ lessons: [Minutes], _ timetable: Timetable, _ today: Day) -> String {
        let topic = about(question.subject), day: Day = question.range?.lowerBound ?? today.adding(1)
        let items = Belongings.items(on: day, timetable: timetable, minutes: lessons).filter { isAbout(question, $0.subject) }
        guard !items.isEmpty else { return "\(day.label)の\(topic)持ち物は、議事録に書かれていませんでした。" }
        return list("\(day.label)の\(topic)持ち物です。", items.map { "・\($0.subject)：\($0.text)" })
    }

    private static func aboutLessons(_ question: Question, _ lessons: [Minutes]) -> String {
        var found = lessons.filter { isAbout(question, $0.subject) }
        if let range = question.range { found = found.filter { range.contains($0.date) } }
        found.sort { a, b in a.date == b.date ? (a.period ?? 0) > (b.period ?? 0) : a.date > b.date }
        if question.latest { found = Array(found.prefix(1)) } else if question.range == nil { found = Array(found.prefix(3)) }
        let target = about(question.when) + about(question.subject)
        guard !found.isEmpty else { return "\(target)授業の議事録は見つかりませんでした。" }
        let lines = found.map { item -> String in
            let line = "・\(item.date.label) \(periodLabel(item.period)) \(item.subject)「\(item.title)」"
            guard let point = points(of: item, under: SubjectTemplate.keyPoints).first else { return line }
            return line + "\n　" + point
        }
        return list("\(target)授業です。", lines)
    }

    /// 見出しの下に書かれた行
    private static func points(of minutes: Minutes, under heading: String) -> [String] {
        guard let section = MinutesText.sections(of: minutes.body).first(where: { $0.heading == heading }) else { return [] }
        return section.lines.map { NoteLine($0).plain }.filter { !$0.isEmpty }
    }
}

extension Day {
    static var distantFuture: Day { Day("9999-12-31") ?? Day() }
}
