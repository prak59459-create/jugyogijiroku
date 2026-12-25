import Foundation
import Observation

/// 授業ごとの、議事録の外に持つこと（お気に入り、単元、タグ、かぎ、線）
public struct LessonExtra: Codable, Equatable, Sendable {
    public var favorite = false
    public var unit: String?
    public var tags: [String] = []
    /// 開く時に、本人か確かめる
    public var locked: Bool?
    /// 議事録に引いた線（行の言葉と色）
    public var marks: [LineMark]?
    /// 外の AI に送る文を見て、名前の見落としがないと確かめた
    public var sendChecked: Bool?

    public var isEmpty: Bool { self == LessonExtra() }
}

/// 議事録に引いた線
public struct LineMark: Codable, Equatable, Hashable, Sendable {
    public enum Color: String, Codable, CaseIterable, Sendable {
        case yellow, pink, blue, green

        public var label: String {
            switch self {
            case .yellow: "黄"
            case .pink: "赤"
            case .blue: "青"
            case .green: "緑"
            }
        }
    }

    /// 線を引いた行（MinutesText.lineKey の形）
    public var line: String
    public var color: Color

    public init(line: String, color: Color) {
        self.line = line
        self.color = color
    }
}

/// 授業ごとの付け足しを持ち、extras.json に書く
@MainActor @Observable
public final class ExtrasStore {
    public private(set) var items: [String: LessonExtra] = [:]
    @ObservationIgnored public var onChange: () -> Void = {}
    @ObservationIgnored private let file: URL

    public init(data folder: URL) {
        file = folder.appending(path: "extras.json")
        items = JSONFile.readOrSetAside([String: LessonExtra].self, at: file).value ?? [:]
    }

    public subscript(id: String) -> LessonExtra { items[id] ?? LessonExtra() }

    public func change(_ id: String, _ edit: (inout LessonExtra) -> Void) throws {
        var extra = self[id]
        edit(&extra)
        var new = items
        new[id] = extra.isEmpty ? nil : extra
        guard new != items else { return }
        try JSONFile.write(new, to: file)
        items = new
        onChange()
    }

    /// 保存先から戻した分を足す。今ある分を優先する。
    public func absorb(_ other: [String: LessonExtra]) throws {
        let new = other.merging(items) { _, mine in mine }
        guard new != items else { return }
        try JSONFile.write(new, to: file)
        items = new
        onChange()
    }

    public var units: [String] { Array(Set(items.values.compactMap(\.unit))).sorted() }
    public var tags: [String] { Array(Set(items.values.flatMap(\.tags))).sorted() }
}

/// 関係のある授業。同じ言葉がたくさん出てくる授業を探す。
public enum RelatedLessons {
    /// 議事録の中の用語。録音の時刻、ページの番号、「宿題」のような言葉は、関係のない授業にも出てくるので使わない。
    public static func terms(of minutes: Minutes) -> Set<String> {
        let text = MinutesText.sections(of: minutes.body).filter { $0.heading != SubjectTemplate.supplement && $0.heading != SubjectTemplate.memo }
            .flatMap(\.lines).joined(separator: "\n")
        // 「2次関数」は使い、「24ページ」は使わない
        return Set(Letters.runs(of: minutes.title + "\n" + MinutesText.withoutTimes(text)).filter { run in Records.isTerm(String(run.drop { $0.isNumber })) })
    }

    public struct Related: Identifiable, Equatable, Sendable {
        public var minutes: Minutes
        /// 両方に出てきた言葉
        public var shared: [String]
        public var score: Double
        public var id: String { minutes.id }
    }

    public static func related(to minutes: Minutes, in all: [Minutes], limit: Int = 5, terms: (Minutes) -> Set<String> = RelatedLessons.terms) -> [Related] {
        let mine = terms(minutes)
        guard !mine.isEmpty else { return [] }
        let scored = all.filter { $0.id != minutes.id && !MinutesDigest.isDigest($0.id) }.map { other -> Related in
            let theirs = terms(other), shared = mine.intersection(theirs)
            let score = Double(shared.count) / Double(max(mine.union(theirs).count, 1)) + (other.subject == minutes.subject ? 0.05 : 0)
            let words = shared.sorted { ($0.count, $0) > ($1.count, $1) }
            return Related(minutes: other, shared: Array(words.prefix(5)), score: score)
        }
        return Array(scored.filter { $0.shared.count >= 2 }.sorted { $0.score > $1.score }.prefix(limit))
    }
}

/// 用語の索引。辞書の語とカードの問いが、どの授業に出てきたか。
public enum TermIndex {
    public struct Entry: Equatable, Identifiable, Sendable {
        public var term: String
        public var lessons: [String]

        public init(term: String, lessons: [String]) {
            self.term = term
            self.lessons = lessons
        }
        public var id: String { term }
    }

    public static func build(terms: [String], minutes: [Minutes]) -> [Entry] {
        let finder = WordFinder(Set(terms.filter { $0.count >= 2 }))
        var lessons: [String: [String]] = [:]
        for item in minutes.filter({ !MinutesDigest.isDigest($0.id) }).sorted(by: { $0.date < $1.date }) {
            for term in finder.words(in: item.title + "\n" + item.body) { lessons[term, default: []].append(item.id) }
        }
        let entries = lessons.map { Entry(term: $0.key, lessons: $0.value) }
        let read = zip(entries, Reading.romaji(all: entries.map(\.term))).map { (entry: $0, reading: $1) }
        return read.sorted { ($0.reading, $0.entry.term) < ($1.reading, $1.entry.term) }.map(\.entry)
    }
}

/// 学年。4 月 1 日から始まる。
public enum SchoolYear {
    /// その日の学年の始まり
    public static func start(of day: Day, month: Int = 4) -> Day {
        let year = day.month >= month ? day.year : day.year - 1
        return Day(String(format: "%04d-%02d-01", year, month)) ?? day
    }

    /// 一覧でしまっておく境目。学年が始まってから 30 日の間は、前の学年も出しておく。
    public static func hiddenBefore(_ today: Day, month: Int = 4) -> Day? {
        let start = start(of: today, month: month)
        return start.days(until: today) >= 30 ? start : nil
    }
}
