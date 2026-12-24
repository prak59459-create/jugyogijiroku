import Foundation

/// このアプリが使うサーバーの版。これより古いと、共有ページや AI の道具の一部が使えない。
enum ServerFeatures {
    static let version = 2
}

/// AI が MCP で送ってきた届け物。アプリを開いた時に取り込む。
struct InboxItem: Decodable, Sendable {
    struct Cards: Decodable, Sendable {
        struct Pair: Decodable, Sendable {
            var front: String
            var back: String
        }

        var minutesId: String?
        var subject: String
        var cards: [Pair]
    }

    struct TimetableChange: Decodable, Sendable {
        var weekday: String
        var period: Int
        var subject: String
        var week: String?
    }

    struct GlossaryTerms: Decodable, Sendable {
        struct Term: Decodable, Sendable {
            var term: String
            var reading: String?
            var subject: String?
        }

        var terms: [Term]
    }

    enum Content: Sendable {
        case cards(Cards)
        case timetable(TimetableChange)
        case glossary(GlossaryTerms)
        /// 新しいサーバーにだけある届け物
        case unknown
    }

    var id: String
    var content: Content

    private enum CodingKeys: String, CodingKey {
        case id, kind, data
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .id)
        switch try fields.decode(String.self, forKey: .kind) {
        case "cards": content = try .cards(fields.decode(Cards.self, forKey: .data))
        case "timetable": content = try .timetable(fields.decode(TimetableChange.self, forKey: .data))
        case "glossary": content = try .glossary(fields.decode(GlossaryTerms.self, forKey: .data))
        default: content = .unknown
        }
    }
}

/// 届け物を、カード、時間割、辞書に入れる
enum InboxApplier {
    /// 時間割にある、月曜から土曜
    private static let weekdays = ["月", "火", "水", "木", "金", "土"]

    /// 「月」を、Day.weekday の数（日曜が 1）にする
    static func weekday(_ text: String) -> Int? {
        weekdays.firstIndex(of: text.trimmingCharacters(in: .whitespaces)).map { $0 + 2 }
    }

    static func cards(_ payload: InboxItem.Cards, minutes: Minutes?) -> [Card] {
        let minutesId = minutes?.id ?? payload.minutesId ?? "ai"
        let subject = minutes?.subject ?? payload.subject
        var seen = Set<String>()
        return payload.cards.compactMap { (pair: InboxItem.Cards.Pair) -> Card? in
            let front = pair.front.trimmingCharacters(in: .whitespacesAndNewlines)
            let back = pair.back.trimmingCharacters(in: .whitespacesAndNewlines)
            let id = Card.id(minutesId: minutesId, front: front)
            guard !front.isEmpty, !back.isEmpty, seen.insert(id).inserted else { return nil }
            return Card(id: id, minutesId: minutesId, subject: subject, front: front, back: back)
        }
    }

    /// 直せたら true
    static func apply(_ change: InboxItem.TimetableChange, to timetable: inout Timetable) -> Bool {
        guard let weekday = weekday(change.weekday), (1...12).contains(change.period) else { return false }
        timetable.setSubject(change.subject.trimmingCharacters(in: .whitespaces), weekday: weekday, period: change.period, isWeekB: change.week == "B")
        return true
    }

    /// 新しく足した言葉の数。もうある言葉には、読みだけを足す。
    @discardableResult
    static func apply(_ payload: InboxItem.GlossaryTerms, to glossary: inout Glossary) -> Int {
        var added = 0
        for term in payload.terms {
            let word = term.term.trimmingCharacters(in: .whitespaces)
            let reading = (term.reading ?? "").trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty else { continue }
            if let index = glossary.entries.firstIndex(where: { $0.word == word }) {
                if !reading.isEmpty, reading != word, !glossary.entries[index].misheard.contains(reading) {
                    glossary.entries[index].misheard.append(reading)
                }
            } else {
                let readings = reading.isEmpty || reading == word ? [] : [reading]
                glossary.entries.append(GlossaryEntry(word: word, misheard: readings, subject: term.subject ?? ""))
                added += 1
            }
        }
        return added
    }
}

/// AI が読む、時間割と辞書
enum ProfileSnapshot {
    struct Period: Encodable, Equatable, Sendable {
        var number: Int
        var start: String
        var end: String
    }

    struct Table: Encodable, Equatable, Sendable {
        var periods: [Period]
        /// 曜日ごとに、1 時限目からの科目。空は授業なし。
        var days: [String: [String]]
        /// A週とB週で違う時の、B週
        var weekB: [String: [String]]?
    }

    struct Term: Encodable, Equatable, Sendable {
        var term: String
        var readings: [String]
        var subject: String?
    }

    struct Body: Encodable {
        var timetable: Table
        var glossary: [Term]
    }

    private static let names = ["月": 2, "火": 3, "水": 4, "木": 5, "金": 6, "土": 7]

    static func table(_ timetable: Timetable) -> Table {
        let numbers = timetable.periods.map(\.number)
        func days(isWeekB: Bool) -> [String: [String]] {
            var result: [String: [String]] = [:]
            for (name, weekday) in names {
                let subjects = numbers.map { timetable.subject(weekday: weekday, period: $0, isWeekB: isWeekB) }
                if subjects.contains(where: { !$0.isEmpty }) { result[name] = subjects }
            }
            return result
        }
        let periods = timetable.periods.map { Period(number: $0.number, start: Timetable.time($0.start), end: Timetable.time($0.end)) }
        let weekB = timetable.alternate == nil ? nil : days(isWeekB: true)
        return Table(periods: periods, days: days(isWeekB: false), weekB: weekB)
    }

    static func glossary(_ glossary: Glossary) -> [Term] {
        glossary.entries.filter { !$0.word.isEmpty }.map { entry in
            Term(term: entry.word, readings: entry.misheard, subject: entry.subject.isEmpty ? nil : entry.subject)
        }
    }
}

/// AI が読む文字起こし。1 行に 1 発言、先頭に録音の時刻。
enum TranscriptText {
    static func plain(_ transcript: Transcript, names: NameBook) -> String {
        transcript.spoken.filter { !$0.text.isEmpty }.map { (utterance: Utterance) -> String in
            "[\(Clock.text(utterance.start))] \(utterance.speaker.label): \(names.mask(utterance.text))"
        }.joined(separator: "\n")
    }
}

/// ほかの AI のチャットに貼る文
enum AIPaste {
    static func text(_ minutes: Minutes, names: NameBook) -> String {
        """
        次は、私の授業の議事録です（\(minutes.date.label) \(periodLabel(minutes.period)) \(minutes.subject)）。\
        人の名前は［名前1］のように伏せてあります。これを読んで、私の質問に答えてください。\
        議事録に書かれていないことを補う時は、補ったことが分かるように書いてください。

        # \(minutes.title)

        \(names.mask(minutes.body))
        """
    }
}
