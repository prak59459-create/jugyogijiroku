import Foundation
import MinutesEngine

/// 日本の祝日。法律の決まりから計算する（2000 年から 2099 年まで）。
enum Holidays {
    static func name(of day: Day) -> String? {
        if let name = fixed(day) { return name }
        // 日曜の祝日の後の、最初の祝日でない日は、振替休日
        var previous = day.adding(-1)
        while fixed(previous) != nil {
            if previous.weekday == 1 { return "振替休日" }
            previous = previous.adding(-1)
        }
        // 祝日にはさまれた日は、国民の休日
        if day.weekday != 1, fixed(day.adding(-1)) != nil, fixed(day.adding(1)) != nil { return "国民の休日" }
        return nil
    }

    /// 振替休日と国民の休日を除いた祝日
    private static func fixed(_ day: Day) -> String? {
        let (month, date) = (day.month, day.day)
        // 第 n 月曜日
        let monday = (date - 1) / 7 + 1
        let isMonday = day.weekday == 2
        switch (month, date) {
        case (1, 1): return "元日"
        case (2, 11): return "建国記念の日"
        case (2, 23): return "天皇誕生日"
        case (4, 29): return "昭和の日"
        case (5, 3): return "憲法記念日"
        case (5, 4): return "みどりの日"
        case (5, 5): return "こどもの日"
        case (8, 11): return "山の日"
        case (11, 3): return "文化の日"
        case (11, 23): return "勤労感謝の日"
        default: break
        }
        if isMonday {
            switch (month, monday) {
            case (1, 2): return "成人の日"
            case (7, 3): return "海の日"
            case (9, 3): return "敬老の日"
            case (10, 2): return "スポーツの日"
            default: break
            }
        }
        let years = Double(day.year - 1980), leaps = (Double(day.year - 1980) / 4).rounded(.down)
        if month == 3, date == Int((20.8431 + 0.242194 * years - leaps).rounded(.down)) { return "春分の日" }
        if month == 9, date == Int((23.2488 + 0.242194 * years - leaps).rounded(.down)) { return "秋分の日" }
        return nil
    }
}

/// 宿題の締切の知らせ。前の日の夜と、当日の朝。
public enum DeadlineAlarms {
    public struct Alarm: Equatable, Sendable {
        public var id: String
        public var date: Date
        public var title: String
        public var body: String
    }

    /// evening と morning は 0 時からの分
    public static func plan(_ homework: [Homework], now: Date = Date(), evening: Int = 19 * 60, morning: Int = 7 * 60, limit: Int = 60) -> [Alarm] {
        var alarms: [Alarm] = []
        for item in homework where !item.done {
            guard let due = item.due else { continue }
            let before = due.adding(-1)
            for (day, minutes, when) in [(before, evening, "明日まで"), (due, morning, "今日まで")] {
                guard let date = Day.calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day.date), date > now else { continue }
                alarms.append(Alarm(id: "hw-\(item.id)-\(when == "今日まで" ? "morning" : "evening")", date: date, title: "\(item.subject)の宿題は\(when)", body: item.text))
            }
        }
        // iPadOS が覚えておける知らせの数には限りがあるので、近いものから
        return Array(alarms.sorted { $0.date < $1.date }.prefix(limit))
    }
}

/// カレンダーのアプリに読み込める形（iCalendar）
public enum CalendarFile {
    public struct Event: Equatable, Sendable {
        public var id: String
        public var day: Day
        public var title: String
        public var note = ""

        public init(id: String, day: Day, title: String, note: String = "") {
            self.id = id
            self.day = day
            self.title = title
            self.note = note
        }
    }

    public static func text(_ events: [Event], stamp: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//jugyogijiroku//minutes//JA", "CALSCALE:GREGORIAN"]
        for event in events {
            lines += [
                "BEGIN:VEVENT", "UID:\(event.id)@jugyogijiroku", "DTSTAMP:\(formatter.string(from: stamp))",
                "DTSTART;VALUE=DATE:\(compact(event.day))", "DTEND;VALUE=DATE:\(compact(event.day.adding(1)))",
                "SUMMARY:\(escape(event.title))",
            ]
            if !event.note.isEmpty { lines.append("DESCRIPTION:\(escape(event.note))") }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.flatMap(fold).joined(separator: "\r\n") + "\r\n"
    }

    private static func compact(_ day: Day) -> String { day.description.replacingOccurrences(of: "-", with: "") }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    /// 1 行は 75 バイトまで。続きは、空白で始まる次の行にする。
    private static func fold(_ line: String) -> [String] {
        var lines: [String] = [], current = "", size = 0
        for character in line {
            let bytes = String(character).utf8.count
            if size + bytes > (lines.isEmpty ? 75 : 74) {
                lines.append(lines.isEmpty ? current : " " + current)
                current = ""
                size = 0
            }
            current.append(character)
            size += bytes
        }
        lines.append(lines.isEmpty ? current : " " + current)
        return lines
    }
}

/// 次の授業の持ち物と、テストまでの日数
public enum Belongings {
    private static let words = #/持って|持ち物|持参|用意|忘れず|忘れない|準備/#

    /// その日の授業の、前の議事録の「次回」にある持ち物
    public static func items(on day: Day, timetable: Timetable, minutes: [Minutes]) -> [(subject: String, text: String)] {
        var found: [(subject: String, text: String)] = []
        for subject in Set(timetable.slots(on: day).map(\.subject)).sorted() {
            guard let last = minutes.filter({ $0.subject == subject && $0.date < day }).max(by: { $0.date < $1.date }) else { continue }
            let lines = MinutesText.sections(of: last.body).first { $0.heading == SubjectTemplate.next }?.lines ?? []
            for line in lines {
                let text = NoteLine(line).plain
                if !text.isEmpty, text.contains(words) { found.append((subject, text)) }
            }
        }
        return found
    }
}

/// テストの日付
public enum ExamDates {
    public struct Exam: Equatable, Sendable {
        public var subject: String
        public var day: Day
        public var text: String
    }

    /// 議事録の「テスト範囲」に書かれた日付
    public static func written(in minutes: Minutes) -> [Exam] {
        let lines = MinutesText.sections(of: minutes.body).first { $0.heading == SubjectTemplate.exam }?.lines ?? []
        return lines.compactMap { line -> Exam? in
            let text = NoteLine(line).plain
            guard text.contains("-"), let match = text.firstMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}/#), let day = Day(String(match.0)) else { return nil }
            return Exam(subject: minutes.subject, day: day, text: text)
        }
    }

    /// 今日より後のもの。同じ科目の同じ日は 1 つにする。
    public static func upcoming(_ exams: [Exam], from today: Day) -> [Exam] {
        var found: [Exam] = []
        for exam in exams where exam.day >= today && !found.contains(where: { $0.subject == exam.subject && $0.day == exam.day }) { found.append(exam) }
        return found.sorted { ($0.day, $0.subject) < ($1.day, $1.subject) }
    }

    public static func upcoming(_ minutes: [Minutes], from today: Day) -> [Exam] { upcoming(minutes.flatMap(written), from: today) }
}

/// 時間割の写真から読んだ文字を、表に並べる
public enum TimetableReader {
    public struct Piece: Equatable, Sendable {
        public var text: String
        /// 写真の中の真ん中（左上を 0、右下を 1 とする）
        public var x: Double
        public var y: Double

        public init(text: String, x: Double, y: Double) {
            self.text = text
            self.x = x
            self.y = y
        }
    }

    private static let weekdays = ["日": 1, "月": 2, "火": 3, "水": 4, "木": 5, "金": 6, "土": 7]

    /// 曜日の見出しと時限の番号を探し、残りの文字を、いちばん近い列と行に入れる。科目は、知っている科目に近ければ、その名前にする。
    public static func read(_ pieces: [Piece], subjects: [String]) -> [Int: [Int: String]] {
        var columns: [(weekday: Int, x: Double, y: Double)] = [], rows: [(period: Int, x: Double, y: Double)] = []
        var others: [Piece] = []
        for piece in pieces {
            let text = piece.text.trimmingCharacters(in: .whitespaces)
            let short = text.replacing(#/曜日?|\(|\)|（|）/#, with: "")
            if let weekday = weekdays[short] {
                columns.append((weekday, piece.x, piece.y))
            } else if let match = text.wholeMatch(of: #/([1-9１-９])\s*(?:限|時間目|時限)?/#), let number = Int(String(match.1).applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? "") {
                rows.append((number, piece.x, piece.y))
            } else if !text.isEmpty {
                others.append(piece)
            }
        }
        guard !columns.isEmpty, !rows.isEmpty else { return [:] }
        let headerY = columns.map { $0.y }.reduce(0, +) / Double(columns.count), labelX = rows.map { $0.x }.reduce(0, +) / Double(rows.count)
        var table: [Int: [Int: String]] = [:]
        for piece in others where piece.y > headerY && piece.x > labelX {
            guard let column = columns.min(by: { abs($0.x - piece.x) < abs($1.x - piece.x) }),
                  let row = rows.min(by: { abs($0.y - piece.y) < abs($1.y - piece.y) }) else { continue }
            let name = subjects.max { TextDiff.similarity($0, piece.text) < TextDiff.similarity($1, piece.text) }
            let subject = name.map { TextDiff.similarity($0, piece.text) >= 0.5 || piece.text.contains($0) ? $0 : piece.text } ?? piece.text
            table[column.weekday, default: [:]][row.period] = subject
        }
        return table
    }
}
