import Foundation

struct Timetable: Codable, Equatable {
    struct Period: Codable, Equatable, Identifiable {
        var number: Int
        /// 0時からの分
        var start: Int
        var end: Int
        var id: Int { number }

        var label: String { "\(Timetable.time(start))–\(Timetable.time(end))" }
    }

    struct Slot: Identifiable, Equatable {
        var period: Period
        var subject: String
        var id: Int { period.number }
    }

    var periods: [Period] = Timetable.standardPeriods
    /// 曜日（1 = 日曜）→ 時限 → 科目
    var subjects: [Int: [Int: String]] = [:]

    /// 1コマ50分、休み時間10分、昼休みは4時間目の後
    static let standardPeriods: [Period] = [530, 590, 650, 710, 805, 865].enumerated().map {
        Period(number: $0.offset + 1, start: $0.element, end: $0.element + 50)
    }

    static func time(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    static func minutes(of date: Date) -> Int {
        let parts = Day.calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    subscript(weekday: Int, period: Int) -> String {
        get { subjects[weekday]?[period] ?? "" }
        set { subjects[weekday, default: [:]][period] = newValue.isEmpty ? nil : newValue }
    }

    var isEmpty: Bool { subjects.values.allSatisfy(\.isEmpty) }

    func slots(on day: Day) -> [Slot] {
        periods.compactMap { period in
            let subject = self[day.weekday, period.number]
            return subject.isEmpty ? nil : Slot(period: period, subject: subject)
        }
    }

    /// 今の時限。始まる10分前から次の時限として扱う。
    func period(at date: Date) -> Period? {
        let now = Timetable.minutes(of: date)
        return periods.last { $0.start - 10 <= now && now < $0.end }
    }

    /// 録音の日時と長さから、どの授業かを推測する。
    /// 日時は録り始めのことも録り終わりのこともあるので、授業と長く重なる方を採る。
    /// isSure は、録音か授業の半分より長く重なる時。
    func guess(recordedAt date: Date, seconds: Double) -> (slot: Slot, start: Date, isSure: Bool)? {
        var best: (slot: Slot, start: Date, overlap: Double)?
        for start in [date, date.addingTimeInterval(-seconds)] {
            let from = Double(Timetable.minutes(of: start)), to = from + seconds / 60
            for slot in slots(on: Day(start)) {
                let overlap = min(to, Double(slot.period.end)) - max(from, Double(slot.period.start))
                if overlap > max(best?.overlap ?? 0, 0) { best = (slot, start, overlap) }
            }
        }
        return best.map { best in
            let length = min(seconds / 60, Double(best.slot.period.end - best.slot.period.start))
            return (slot: best.slot, start: best.start, isSure: best.overlap * 2 > length)
        }
    }

    /// その日より後で、同じ科目がある最初の日
    func nextDay(of subject: String, after day: Day) -> Day? {
        (1...14).lazy.map { day.adding($0) }.first { next in slots(on: next).contains { $0.subject == subject } }
    }

    /// その日のその時限の、始まりと終わり
    func range(of period: Int, on day: Day) -> ClosedRange<Date>? {
        guard let period = periods.first(where: { $0.number == period }), period.start <= period.end,
              let start = Timetable.date(period.start, on: day), let end = Timetable.date(period.end, on: day) else { return nil }
        return start...max(start, end)
    }

    func end(of period: Int, on day: Day) -> Date? { range(of: period, on: day)?.upperBound }

    private static func date(_ minutes: Int, on day: Day) -> Date? {
        Day.calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day.date)
    }

    /// 始まる 1 分前から、始まって 10 分後までの授業
    func starting(at date: Date) -> Slot? {
        let now = Timetable.minutes(of: date)
        return slots(on: Day(date)).last { $0.period.start - 1 <= now && now < min($0.period.start + 10, $0.period.end) }
    }

    /// この後、limit 分以内に始まる授業
    func next(from date: Date, within limit: Int) -> Slot? {
        let now = Timetable.minutes(of: date)
        return slots(on: Day(date)).first { $0.period.start - 1 > now && $0.period.start - now <= limit }
    }
}

/// 科目ごとの議事録の見出し
struct SubjectTemplate: Codable, Equatable, Identifiable {
    var subject: String
    var sections: [String]
    /// この科目の議事録を書く AI への頼み方
    var request: String?
    var id: String { subject }

    static let standard: [SubjectTemplate] = [
        .init(subject: "国語", sections: ["作品と作者", "漢字・語句", "読み取りのポイント"]),
        .init(subject: "数学", sections: ["公式・定理", "例題と解き方", "間違えやすい所"]),
        .init(subject: "理科", sections: ["重要語句", "実験・観察", "公式・法則"]),
        .init(subject: "社会", sections: ["重要語句", "人物・年号", "背景と流れ"]),
        .init(subject: "英語", sections: ["単語・熟語", "文法", "本文のポイント"]),
        .init(subject: "情報・専門", sections: ["重要語句", "手順・操作", "演習"]),
    ]

    static let keyPoints = "要点"
    static let flow = "授業の流れ"
    static let questions = "質疑応答"
    static let homework = "宿題"
    static let exam = "テスト範囲"
    static let next = "次回"
    static let supplement = "AIの補足"
    /// 前回の議事録とのつながり。書いた後に足す。
    static let connection = "前回とのつながり"
    static let memo = "自分のメモ"
    /// AI に最後に書かせる。議事録の見出しにはしない。
    static let title = "題名"

    /// 科目の見出しを、共通の見出しの間に入れる
    static func headings(for subject: String, in templates: [SubjectTemplate]) -> [String] {
        let sections = templates.first { $0.subject == subject }?.sections ?? ["重要語句"]
        var headings: [String] = []
        for heading in [keyPoints, flow] + sections + [questions, homework, exam, next, supplement] where !headings.contains(heading) && heading != memo && heading != title {
            headings.append(heading)
        }
        return headings
    }
}
