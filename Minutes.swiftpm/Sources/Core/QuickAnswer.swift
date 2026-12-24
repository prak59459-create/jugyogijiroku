import Foundation

/// 「先週の理科の宿題なに」のような問いに、手元の記録から答える。AI は使わない。
enum QuickAnswer {
    enum Kind: Equatable, Sendable {
        case homework, exam, belongings, lessons
    }

    struct Question: Equatable, Sendable {
        var subject: String?
        var range: ClosedRange<Day>?
        var kind: Kind
        /// 範囲の言い方（「先週」など）。範囲がなければ空。
        var when = ""
        /// 「前回」「この前」
        var latest = false
    }

    private static let weekdays: [(name: String, weekday: Int)] = [
        ("月曜", 2), ("火曜", 3), ("水曜", 4), ("木曜", 5), ("金曜", 6), ("土曜", 7), ("日曜", 1),
    ]

    static func parse(_ text: String, subjects: [String], today: Day) -> Question {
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

    static func answer(_ question: Question, homework: [Homework], minutes: [Minutes], timetable: Timetable, today: Day) -> String {
        let subject = question.subject ?? "", lessons = minutes.filter { !MinutesDigest.isDigest($0.id) }
        let named = question.when.isEmpty ? "" : question.when + "の"
        let topic = subject.isEmpty ? "" : subject + "の"
        switch question.kind {
        case .homework:
            let dates = Dictionary(lessons.map { ($0.id, $0.date) }) { first, _ in first }
            let found = homework.filter { item in
                guard question.subject == nil || item.subject == subject else { return false }
                guard let range = question.range else { return !item.done }
                let given = item.minutesId.flatMap { dates[$0] }
                let isGiven = given.map { range.contains($0) } ?? false, isDue = item.due.map { range.contains($0) } ?? false
                return isGiven || isDue
            }
            .sorted { ($0.due ?? .distantFuture, $0.subject) < ($1.due ?? .distantFuture, $1.subject) }
            guard !found.isEmpty else { return "\(named)\(topic)宿題は見つかりませんでした。" }
            let lines = found.map { item -> String in
                let due = item.due.map { "（\($0.label)まで）" } ?? ""
                return "・\(item.subject)：\(item.text)\(due)\(item.done ? "（終わった）" : "")"
            }
            return "\(named)\(topic)宿題は\(found.count)件です。\n" + lines.joined(separator: "\n")
        case .exam:
            var exams = ExamDates.upcoming(lessons, from: today).filter { question.subject == nil || $0.subject == subject }
            if let range = question.range { exams = exams.filter { range.contains($0.day) } }
            if !exams.isEmpty {
                let lines = exams.map { exam -> String in
                    let days = today.days(until: exam.day)
                    return "・\(exam.subject)：\(exam.day.label)（\(days == 0 ? "今日" : "あと\(days)日")）\(exam.text)"
                }
                return "\(topic)テストは\(exams.count)件です。\n" + lines.joined(separator: "\n")
            }
            // 日付がなくても、範囲が書かれていれば出す
            let written = lessons.filter { question.subject == nil || $0.subject == subject }.sorted { $0.date > $1.date }.compactMap { item -> String? in
                let lines = MinutesText.sections(of: item.body).first { $0.heading == SubjectTemplate.exam }?.lines.map { NoteLine($0).plain }.filter { !$0.isEmpty } ?? []
                return lines.isEmpty ? nil : "・\(item.subject)（\(item.date.label)の授業）：" + lines.joined(separator: "、")
            }
            guard !written.isEmpty else { return "\(topic)テストのことは、議事録に書かれていませんでした。" }
            return "\(topic)テスト範囲が書かれた授業です。\n" + written.prefix(3).joined(separator: "\n")
        case .belongings:
            let day = question.range?.lowerBound ?? today.adding(1)
            let items = Belongings.items(on: day, timetable: timetable, minutes: lessons).filter { question.subject == nil || $0.subject == subject }
            guard !items.isEmpty else { return "\(day.label)の\(topic)持ち物は、議事録に書かれていませんでした。" }
            return "\(day.label)の\(topic)持ち物です。\n" + items.map { "・\($0.subject)：\($0.text)" }.joined(separator: "\n")
        case .lessons:
            var found = lessons.filter { question.subject == nil || $0.subject == subject }
            if let range = question.range { found = found.filter { range.contains($0.date) } }
            found.sort { ($0.date, $0.period ?? 0) > ($1.date, $1.period ?? 0) }
            if question.latest || question.range == nil { found = Array(found.prefix(question.latest ? 1 : 3)) }
            guard !found.isEmpty else { return "\(named)\(topic)授業の議事録は見つかりませんでした。" }
            let lines = found.map { item -> String in
                let point = MinutesText.sections(of: item.body).first { $0.heading == SubjectTemplate.keyPoints }?.lines
                    .map { NoteLine($0).plain }.first { !$0.isEmpty }
                return "・\(item.date.label) \(periodLabel(item.period)) \(item.subject)「\(item.title)」" + (point.map { "\n　\($0)" } ?? "")
            }
            return "\(named)\(topic)授業です。\n" + lines.joined(separator: "\n")
        }
    }
}

extension Day {
    static var distantFuture: Day { Day("9999-12-31") ?? Day() }
}
