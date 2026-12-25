import Foundation

public struct Timetable: Codable, Equatable, Sendable {
    public struct Period: Codable, Equatable, Identifiable, Sendable {
        public var number: Int
        /// 0時からの分
        public var start: Int
        public var end: Int

        public init(number: Int, start: Int, end: Int) {
            self.number = number
            self.start = start
            self.end = end
        }
        public var id: Int { number }

        public var label: String { "\(Timetable.time(start))–\(Timetable.time(end))" }
    }

    public struct Slot: Identifiable, Equatable {
        public var period: Period
        public var subject: String
        public var teacher = ""
        public var room = ""
        public var id: Int { period.number }
    }

    /// 先生の名前と教室
    public struct Detail: Codable, Equatable, Sendable {
        public var teacher = ""
        public var room = ""

        public init(teacher: String = "", room: String = "") {
            self.teacher = teacher
            self.room = room
        }
    }

    /// 短縮授業や行事で、時間が変わる日。periods が空なら、授業のない日。
    public struct SpecialDay: Codable, Equatable, Identifiable, Sendable {
        public var id = UUID()
        public var day: Day
        public var note = ""
        public var periods: [Period]

        public init(id: UUID = UUID(), day: Day, note: String = "", periods: [Period]) {
            self.id = id
            self.day = day
            self.note = note
            self.periods = periods
        }
    }

    /// 夏休みなどの長い休み
    public struct Vacation: Codable, Equatable, Identifiable, Sendable {
        public var id = UUID()
        public var name: String
        public var start: Day
        public var end: Day

        public init(id: UUID = UUID(), name: String, start: Day, end: Day) {
            self.id = id
            self.name = name
            self.start = start
            self.end = end
        }
    }

    public var periods: [Period] = Timetable.standardPeriods
    /// 曜日（1 = 日曜）→ 時限 → 科目
    public var subjects: [Int: [Int: String]] = [:]
    /// B 週の科目。A 週と B 週がなければ nil。
    public var alternate: [Int: [Int: String]]?
    /// A 週の中の 1 日。その週と、2 週ごとの週を A 週とする。
    public var anchor: Day?
    /// 「曜日-時限」→ 先生と教室
    public var details: [String: Detail]?
    public var specials: [SpecialDay]?
    public var vacations: [Vacation]?
    /// 祝日に授業を出さない。nil なら出さない。
    public var keepsHolidays: Bool?

    public init() {}

    /// 1コマ50分、休み時間10分、昼休みは4時間目の後
    static let standardPeriods: [Period] = [530, 590, 650, 710, 805, 865].enumerated().map {
        Period(number: $0.offset + 1, start: $0.element, end: $0.element + 50)
    }

    public static func time(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    public static func minutes(of date: Date) -> Int {
        let parts = Day.calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    public subscript(weekday: Int, period: Int) -> String {
        get { subjects[weekday]?[period] ?? "" }
        set { subjects[weekday, default: [:]][period] = newValue.isEmpty ? nil : newValue }
    }

    public var isEmpty: Bool { subjects.values.allSatisfy(\.isEmpty) }

    /// A 週か B 週の、その曜日と時限の科目
    public func subject(weekday: Int, period: Int, isWeekB: Bool) -> String {
        let table = isWeekB ? alternate ?? [:] : subjects
        return table[weekday]?[period] ?? ""
    }

    public mutating func setSubject(_ name: String, weekday: Int, period: Int, isWeekB: Bool) {
        guard isWeekB else { return self[weekday, period] = name }
        var table = alternate ?? subjects
        table[weekday, default: [:]][period] = name.isEmpty ? nil : name
        alternate = table
    }

    public func slots(on day: Day) -> [Slot] {
        guard holiday(on: day) == nil else { return [] }
        let table = isWeekB(day) ? alternate ?? subjects : subjects
        return periods(on: day).compactMap { period in
            let subject = table[day.weekday]?[period.number] ?? ""
            guard !subject.isEmpty else { return nil }
            let detail = details?[Timetable.key(day.weekday, period.number)]
            return Slot(period: period, subject: subject, teacher: detail?.teacher ?? "", room: detail?.room ?? "")
        }
    }

    /// 短縮授業などで時間が変わる日は、その日の時間
    public func periods(on day: Day) -> [Period] {
        specials?.first { $0.day == day }?.periods ?? periods
    }

    /// 授業がない理由（祝日、長い休み、行事）。授業がある日は nil。
    public func holiday(on day: Day) -> String? {
        if let special = specials?.first(where: { $0.day == day }), special.periods.isEmpty { return special.note.isEmpty ? "授業なし" : special.note }
        if let vacation = vacations?.first(where: { $0.start <= day && day <= $0.end }) { return vacation.name }
        if keepsHolidays != true, let name = Holidays.name(of: day) { return name }
        return nil
    }

    /// B 週か
    public func isWeekB(_ day: Day) -> Bool {
        guard alternate != nil, let anchor else { return false }
        let weeks = Int((Double(Timetable.monday(of: anchor).days(until: Timetable.monday(of: day))) / 7).rounded(.down))
        return weeks % 2 != 0
    }

    public static func monday(of day: Day) -> Day { day.adding(-((day.weekday + 5) % 7)) }

    public static func key(_ weekday: Int, _ period: Int) -> String { "\(weekday)-\(period)" }

    /// 今の時限。始まる10分前から次の時限として扱う。
    public func period(at date: Date) -> Period? {
        let now = Timetable.minutes(of: date)
        return periods(on: Day(date)).last { $0.start - 10 <= now && now < $0.end }
    }

    /// 録音の日時と長さから、どの授業かを推測する。
    /// 日時は録り始めのことも録り終わりのこともあるので、授業と長く重なる方を採る。
    /// isSure は、録音か授業の半分より長く重なる時。
    public func guess(recordedAt date: Date, seconds: Double) -> (slot: Slot, start: Date, isSure: Bool)? {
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
    public func nextDay(of subject: String, after day: Day) -> Day? {
        (1...14).lazy.map { day.adding($0) }.first { next in slots(on: next).contains { $0.subject == subject } }
    }

    /// その日のその時限の、始まりと終わり
    public func range(of period: Int, on day: Day) -> ClosedRange<Date>? {
        guard let period = periods(on: day).first(where: { $0.number == period }), period.start <= period.end,
              let start = Timetable.date(period.start, on: day), let end = Timetable.date(period.end, on: day) else { return nil }
        return start...max(start, end)
    }

    public func end(of period: Int, on day: Day) -> Date? { range(of: period, on: day)?.upperBound }

    private static func date(_ minutes: Int, on day: Day) -> Date? {
        Day.calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day.date)
    }

    /// 始まる 1 分前から、始まって 10 分後までの授業
    public func starting(at date: Date) -> Slot? {
        let now = Timetable.minutes(of: date)
        return slots(on: Day(date)).last { $0.period.start - 1 <= now && now < min($0.period.start + 10, $0.period.end) }
    }

    /// この後、limit 分以内に始まる授業
    public func next(from date: Date, within limit: Int) -> Slot? {
        let now = Timetable.minutes(of: date)
        return slots(on: Day(date)).first { $0.period.start - 1 > now && $0.period.start - now <= limit }
    }
}

/// 科目ごとの議事録の見出し
public struct SubjectTemplate: Codable, Equatable, Identifiable {
    public var subject: String
    public var sections: [String]
    /// この科目の議事録を書く AI への頼み方
    public var request: String?
    /// 科目の色（SubjectColor の名前）。nil なら並びの順に決める。
    public var color: String?
    /// 科目のアイコン（SF Symbols の名前）。nil なら科目の名前から決め、"" なら丸だけにする。
    public var icon: String?

    public init(subject: String, sections: [String], request: String? = nil, color: String? = nil, icon: String? = nil) {
        self.subject = subject
        self.sections = sections
        self.request = request
        self.color = color
        self.icon = icon
    }
    public var id: String { subject }

    public static let standard: [SubjectTemplate] = [
        .init(subject: "国語", sections: ["作品と作者", "漢字・語句", "読み取りのポイント"]),
        .init(subject: "数学", sections: ["公式・定理", "例題と解き方", "間違えやすい所"]),
        .init(subject: "理科", sections: ["重要語句", "実験・観察", "公式・法則"]),
        .init(subject: "社会", sections: ["重要語句", "人物・年号", "背景と流れ"]),
        .init(subject: "英語", sections: ["単語・熟語", "文法", "本文のポイント"]),
        .init(subject: "情報・専門", sections: ["重要語句", "手順・操作", "演習"]),
    ]

    public static let keyPoints = "要点"
    public static let flow = "授業の流れ"
    public static let questions = "質疑応答"
    public static let homework = "宿題"
    public static let exam = "テスト範囲"
    public static let next = "次回"
    public static let supplement = "AIの補足"
    /// 前回の議事録とのつながり。書いた後に足す。
    public static let connection = "前回とのつながり"
    public static let memo = "自分のメモ"
    /// AI に最後に書かせる。議事録の見出しにはしない。
    public static let title = "題名"

    /// 科目の見出しを、共通の見出しの間に入れる
    public static func headings(for subject: String, in templates: [SubjectTemplate]) -> [String] {
        let sections = templates.first { $0.subject == subject }?.sections ?? ["重要語句"]
        var headings: [String] = []
        for heading in [keyPoints, flow] + sections + [questions, homework, exam, next, supplement] where !headings.contains(heading) && heading != memo && heading != title {
            headings.append(heading)
        }
        return headings
    }
}
