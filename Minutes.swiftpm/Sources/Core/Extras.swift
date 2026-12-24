import Foundation
import Observation

/// 授業ごとの、議事録の外に持つこと（お気に入り、単元、タグ、かぎ、線）
struct LessonExtra: Codable, Equatable, Sendable {
    var favorite = false
    var unit: String?
    var tags: [String] = []
    /// 開く時に、本人か確かめる
    var locked: Bool?
    /// 議事録に引いた線（行の言葉と色）
    var marks: [LineMark]?
    /// 外の AI に送る文を見て、名前の見落としがないと確かめた
    var sendChecked: Bool?

    var isEmpty: Bool { self == LessonExtra() }
}

/// 議事録に引いた線
struct LineMark: Codable, Equatable, Hashable, Sendable {
    enum Color: String, Codable, CaseIterable, Sendable {
        case yellow, pink, blue, green

        var label: String {
            switch self {
            case .yellow: "黄"
            case .pink: "赤"
            case .blue: "青"
            case .green: "緑"
            }
        }
    }

    /// 線を引いた行（MinutesText.lineKey の形）
    var line: String
    var color: Color
}

/// 授業ごとの付け足しを持ち、extras.json に書く
@MainActor @Observable
final class ExtrasStore {
    private(set) var items: [String: LessonExtra] = [:]
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let file: URL

    init(data folder: URL) {
        file = folder.appending(path: "extras.json")
        items = JSONFile.readOrSetAside([String: LessonExtra].self, at: file).value ?? [:]
    }

    subscript(id: String) -> LessonExtra { items[id] ?? LessonExtra() }

    func change(_ id: String, _ edit: (inout LessonExtra) -> Void) throws {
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
    func absorb(_ other: [String: LessonExtra]) throws {
        let new = other.merging(items) { _, mine in mine }
        guard new != items else { return }
        try JSONFile.write(new, to: file)
        items = new
        onChange()
    }

    var units: [String] { Array(Set(items.values.compactMap(\.unit))).sorted() }
    var tags: [String] { Array(Set(items.values.flatMap(\.tags))).sorted() }
}

/// 関係のある授業。同じ言葉がたくさん出てくる授業を探す。
enum RelatedLessons {
    /// 議事録の中の用語。録音の時刻、ページの番号、「宿題」のような言葉は、関係のない授業にも出てくるので使わない。
    static func terms(of minutes: Minutes) -> Set<String> {
        let text = MinutesText.sections(of: minutes.body).filter { $0.heading != SubjectTemplate.supplement && $0.heading != SubjectTemplate.memo }
            .flatMap(\.lines).joined(separator: "\n")
        // 「2次関数」は使い、「24ページ」は使わない
        return Set(Letters.runs(of: minutes.title + "\n" + MinutesText.withoutTimes(text)).filter { run in Records.isTerm(String(run.drop { $0.isNumber })) })
    }

    struct Related: Identifiable, Equatable, Sendable {
        var minutes: Minutes
        /// 両方に出てきた言葉
        var shared: [String]
        var score: Double
        var id: String { minutes.id }
    }

    static func related(to minutes: Minutes, in all: [Minutes], limit: Int = 5, terms: (Minutes) -> Set<String> = RelatedLessons.terms) -> [Related] {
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
enum TermIndex {
    struct Entry: Equatable, Identifiable, Sendable {
        var term: String
        var lessons: [String]
        var id: String { term }
    }

    static func build(terms: [String], minutes: [Minutes]) -> [Entry] {
        let words = Array(Set(terms.filter { $0.count >= 2 }))
        return words.compactMap { term -> Entry? in
            let found = minutes.filter { !MinutesDigest.isDigest($0.id) && ($0.body.contains(term) || $0.title.contains(term)) }
                .sorted { $0.date < $1.date }.map(\.id)
            return found.isEmpty ? nil : Entry(term: term, lessons: found)
        }
        .sorted { Reading.romaji($0.term) < Reading.romaji($1.term) }
    }
}

/// 学年。4 月 1 日から始まる。
enum SchoolYear {
    /// その日の学年の始まり
    static func start(of day: Day, month: Int = 4) -> Day {
        let year = day.month >= month ? day.year : day.year - 1
        return Day(String(format: "%04d-%02d-01", year, month)) ?? day
    }

    /// 一覧でしまっておく境目。学年が始まってから 30 日の間は、前の学年も出しておく。
    static func hiddenBefore(_ today: Day, month: Int = 4) -> Day? {
        let start = start(of: today, month: month)
        return start.days(until: today) >= 30 ? start : nil
    }
}

/// 意味の近さで探す。文をベクトルにしたものを比べる。
enum MeaningSearch {
    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0, left: Float = 0, right: Float = 0
        for index in a.indices {
            dot += a[index] * b[index]
            left += a[index] * a[index]
            right += b[index] * b[index]
        }
        return left > 0 && right > 0 ? dot / (left.squareRoot() * right.squareRoot()) : 0
    }

    struct Item: Equatable, Sendable {
        var key: String
        var vector: [Float]
    }

    struct Found: Equatable, Sendable {
        var key: String
        var score: Float
    }

    /// 似ている順に count 個。似ていないものは出さないよう、全体の平均よりはっきり高いものだけ。
    static func best(_ query: [Float], in items: [Item], count: Int = 10) -> [Found] {
        let scored = items.map { Found(key: $0.key, score: cosine(query, $0.vector)) }
        guard !scored.isEmpty else { return [] }
        let mean = scored.reduce(Float(0)) { $0 + $1.score } / Float(scored.count)
        let spread = (scored.reduce(Float(0)) { $0 + ($1.score - mean) * ($1.score - mean) } / Float(scored.count)).squareRoot()
        return Array(scored.filter { $0.score > mean + max(spread, 0.01) }.sorted { $0.score > $1.score }.prefix(count))
    }
}
