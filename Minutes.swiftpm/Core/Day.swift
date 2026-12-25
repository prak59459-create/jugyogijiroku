import Foundation
import MinutesEngine

/// 暦の日付。端末の暦の設定（和暦など）に左右されないよう、西暦で扱う。
public struct Day: Hashable, Comparable, Codable, CustomStringConvertible, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ja_JP")
        return calendar
    }()

    public init(_ date: Date = Date()) {
        let parts = Day.calendar.dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 1970
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    /// 「2027-04-12」の形だけを受け付ける。存在しない日付は nil。
    public init?(_ text: String) {
        guard let parts = Day.parts(text), parts[0] >= 1, parts[2] >= 1, parts[2] <= Day.length(ofMonth: parts[1], in: parts[0]) else { return nil }
        year = parts[0]
        month = parts[1]
        day = parts[2]
    }

    /// その月の日数。Calendar で調べると、何千枚もあるカードの日付を読む時に待たせる。
    private static func length(ofMonth month: Int, in year: Int) -> Int {
        switch month {
        case 2: year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
        case 4, 6, 9, 11: 30
        case 1...12: 31
        default: 0
        }
    }

    private static func parts(_ text: String) -> [Int]? {
        let fields = text.split(separator: "-", omittingEmptySubsequences: false)
        guard fields.map(\.count) == [4, 2, 2] else { return nil }
        let numbers = fields.compactMap { Int($0) }
        return numbers.count == 3 && numbers.allSatisfy { $0 >= 0 } ? numbers : nil
    }

    private static func date(_ parts: [Int]) -> Date? {
        calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        if let day = Day(text) {
            self = day
            return
        }
        // サーバーは桁数しか確かめないので、02-30 のような日付は翌月に読み替える
        guard let parts = Day.parts(text), let date = Day.date(parts) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "日付ではない: \(text)")
        }
        self.init(date)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// その日の正午
    public var date: Date { Day.date([year, month, day]) ?? Date(timeIntervalSince1970: 0) }

    /// 1 = 日曜、7 = 土曜
    public var weekday: Int { Day.calendar.component(.weekday, from: date) }

    public static let weekdayNames = ["日", "月", "火", "水", "木", "金", "土"]
    var weekdayName: String { Day.weekdayNames[weekday - 1] }

    public var label: String { "\(month)月\(day)日（\(weekdayName)）" }

    public func adding(_ days: Int) -> Day {
        Day(Day.calendar.date(byAdding: .day, value: days, to: date) ?? date)
    }

    public func days(until other: Day) -> Int {
        Day.calendar.dateComponents([.day], from: date, to: other.date).day ?? 0
    }

    public static func < (a: Day, b: Day) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

/// 録音の中の時刻。60分を超えても「65:30」のように分で表す。
public enum Clock {
    public static func text(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    public static func seconds(_ text: some StringProtocol) -> Double? {
        let fields = text.split(separator: ":")
        guard fields.count == 2, let minutes = Int(fields[0]), let seconds = Int(fields[1]), (0..<60).contains(seconds) else { return nil }
        return Double(minutes * 60 + seconds)
    }
}
