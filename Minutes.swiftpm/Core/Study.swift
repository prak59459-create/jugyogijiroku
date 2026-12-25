import Foundation
import Observation

/// 一問一答のカード。忘れたころに出すための記録も持つ。
public struct Card: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var minutesId: String
    public var subject: String
    public var front: String
    public var back: String
    /// 録音の中の、もとになった時刻
    public var time: Double?
    /// 英単語のカード
    public var isEnglish = false
    /// 次に出す日。まだ一度も出していなければ nil。
    public var due: Day?
    /// 次に出すまでの日数
    public var interval = 0
    /// 覚えやすさ。間違えるほど小さくなり、次に出すまでが短くなる。
    var ease = 2.5
    var reviews = 0
    var mistakes = 0
    /// 最後に間違えた
    public var isWrong = false
    /// 初めて答えた日
    var begun: Day?

    public enum Grade: Int, Codable, CaseIterable, Sendable {
        case again, hard, good, easy

        public var label: String {
            switch self {
            case .again: "もう一度"
            case .hard: "難しい"
            case .good: "覚えた"
            case .easy: "かんたん"
            }
        }
    }

    /// 答えた結果から、次に出す日を決める（SuperMemo 2 のやり方を少し簡単にしたもの）
    public mutating func review(_ grade: Grade, on today: Day) {
        if reviews == 0 { begun = today }
        reviews += 1
        switch grade {
        case .again:
            mistakes += 1
            isWrong = true
            interval = 0
            ease = max(1.3, ease - 0.2)
        case .hard:
            isWrong = false
            interval = max(1, Int((Double(max(interval, 1)) * 1.2).rounded()))
            ease = max(1.3, ease - 0.15)
        case .good:
            isWrong = false
            interval = interval == 0 ? 1 : interval == 1 ? 3 : Int((Double(interval) * ease).rounded())
        case .easy:
            isWrong = false
            interval = interval == 0 ? 3 : Int((Double(interval) * ease * 1.3).rounded())
            ease += 0.15
        }
        due = today.adding(interval)
    }

    func isDue(on today: Day) -> Bool { due.map { $0 <= today } ?? true }

    /// 同じ議事録の同じ問いなら、何度作っても同じ id になる
    public static func id(minutesId: String, front: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in front.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return "\(minutesId.prefix(40))-card-\(String(hash, radix: 16))"
    }
}

/// 今日の復習に出すカードを選ぶ
public enum ReviewPlan {
    /// 前に答えて今日までに見直すカードを、古いものから。その後に、まだ答えていないカードを、新しい授業のものから。
    /// 授業のたびにカードが増えて終わらなくならないように、初めて答えるカードは 1 日に limit 枚までにする。
    /// - Parameter dates: 授業の日
    public static func today(_ cards: [Card], dates: [String: Day], on today: Day, new limit: Int) -> [Card] {
        var again: [Card] = [], fresh: [String: [Card]] = [:], left = limit
        for card in cards {
            if card.begun == today { left -= 1 }
            if card.reviews == 0 {
                fresh[card.minutesId, default: []].append(card)
            } else if card.isDue(on: today) {
                again.append(card)
            }
        }
        again.sort { ($0.due ?? today, $0.id) < ($1.due ?? today, $1.id) }
        let lessons = fresh.keys.map { (date: dates[$0] ?? .distantPast, id: $0) }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
        for lesson in lessons where left > 0 {
            // 授業に出てきた順
            let chosen = (fresh[lesson.id] ?? []).sorted { ($0.time ?? .infinity, $0.id) < ($1.time ?? .infinity, $1.id) }.prefix(left)
            again += chosen
            left -= chosen.count
        }
        return again
    }
}

/// 小テストの 1 回分の結果
public struct QuizResult: Codable, Equatable, Sendable {
    public var date: Day
    public var subject: String
    public var total: Int
    public var correct: Int

    public init(date: Day, subject: String, total: Int, correct: Int) {
        self.date = date
        self.subject = subject
        self.total = total
        self.correct = correct
    }
}

/// テストまでの勉強の計画
public struct StudyPlan: Codable, Equatable, Identifiable, Sendable {
    public struct Step: Codable, Equatable, Sendable {
        public var day: Day
        /// その日に復習する議事録
        public var minutes: [String]
        public var done = false
    }

    public var id = UUID().uuidString.lowercased()
    public var subject: String
    public var exam: Day
    public var steps: [Step]
}

/// 勉強の記録。study.json に置く。
public struct StudyData: Codable, Equatable, Sendable {
    public var cards: [String: Card] = [:]
    public var results: [QuizResult] = []
    public var plans: [StudyPlan] = []
    /// 宿題の進み具合（0 から 100）
    public var progress: [String: Int]?
    /// 宿題を終えた日
    public var finished: [String: Day]?

    /// 保存先から戻した記録と、今の記録を合わせる。同じカードは、たくさん答えた方を残す。
    public mutating func merge(_ other: StudyData) {
        for (id, card) in other.cards where (cards[id]?.reviews ?? -1) < card.reviews { cards[id] = card }
        for result in other.results where !results.contains(result) { results.append(result) }
        for plan in other.plans where !plans.contains(where: { $0.id == plan.id }) { plans.append(plan) }
        progress = (other.progress ?? [:]).merging(progress ?? [:]) { _, mine in mine }
        finished = (other.finished ?? [:]).merging(finished ?? [:]) { _, mine in mine }
        results.sort { $0.date < $1.date }
    }
}

/// 勉強の記録を持ち、ファイルに書く
@MainActor @Observable
public final class StudyStore {
    public private(set) var data = StudyData()
    @ObservationIgnored public var onChange: () -> Void = {}
    /// 裏で書けなかった時に呼ぶ
    @ObservationIgnored public var onFailure: (any Error) -> Void = { _ in }
    @ObservationIgnored private let file: URL
    /// 前の記録が後から書かれないように、1 つの列で順に書く
    @ObservationIgnored private let queue = DispatchQueue(label: "study")
    /// まだ書いていない答えがある
    @ObservationIgnored private var waiting: Task<Void, Never>?

    public init(data folder: URL) {
        file = folder.appending(path: "study.json")
        data = JSONFile.readOrSetAside(StudyData.self, at: file).value ?? StudyData()
    }

    public func change(_ edit: (inout StudyData) -> Void) throws {
        var new = data
        edit(&new)
        guard new != data else { return }
        let file = file
        try queue.sync { try JSONFile.write(new, to: file) }
        // 待っていた答えも、一緒に書いた
        waiting?.cancel()
        waiting = nil
        data = new
        onChange()
    }

    /// カードに答えた。カードが何千枚もあると書くのに時間がかかるので、次のカードを待たせないように、少し後に裏で書く。
    public func answer(_ id: String, _ grade: Card.Grade, on today: Day) {
        data.cards[id]?.review(grade, on: today)
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await writeAnswers() }
        }
    }

    /// まだ書いていない答えを、今書く
    public func writeAnswers() async {
        guard waiting != nil else { return }
        waiting = nil
        let new = data, file = file
        do {
            try await queue.run { try JSONFile.write(new, to: file) }
            onChange()
        } catch {
            onFailure(error)
        }
    }

    /// 議事録からカードを作って足す。答えたことのあるカードは、そのまま残す。足した数を返す。
    @discardableResult
    public func add(_ cards: [Card]) throws -> Int {
        var count = 0
        try change { data in
            for card in cards where data.cards[card.id] == nil {
                data.cards[card.id] = card
                count += 1
            }
        }
        return count
    }

    public func absorb(_ other: StudyData) throws { try change { $0.merge(other) } }
}

extension Day {
    /// 並べる時に、まだ日付のないものを先にするための日
    public static let distantPast = Day("1900-01-01") ?? Day()
}

/// 議事録からカードを作る
public enum CardMaker {
    /// 「- 言葉: 意味」の形で書く見出し
    static let termHeadings = ["重要語句", "漢字・語句", "人物・年号", "単語・熟語", "公式・法則", "公式・定理"]

    public static func cards(from minutes: Minutes) -> [Card] {
        var cards: [Card] = []
        func add(_ front: String, _ back: String, time: Double?, english: Bool) {
            let front = front.trimmingCharacters(in: .whitespaces), back = back.trimmingCharacters(in: .whitespaces)
            guard !front.isEmpty, !back.isEmpty, front.count <= 80, back != "なし" else { return }
            let id = Card.id(minutesId: minutes.id, front: front)
            guard !cards.contains(where: { $0.id == id }) else { return }
            cards.append(Card(id: id, minutesId: minutes.id, subject: minutes.subject, front: front, back: back, time: time, isEnglish: english))
        }
        for section in MinutesText.sections(of: minutes.body) {
            if termHeadings.contains(section.heading) {
                for line in section.lines {
                    let note = NoteLine(line)
                    let text = MinutesText.withoutTimes(note.plain)
                    guard let colon = text.firstIndex(where: { isColon($0) }) else { continue }
                    let term = text[..<colon].trimmingCharacters(in: .whitespaces)
                    if term.count <= 40 { add(term, String(text[text.index(after: colon)...]), time: note.times.first, english: section.heading == "単語・熟語") }
                }
            } else if section.heading == SubjectTemplate.questions {
                var question: (text: String, time: Double?)?
                for line in section.lines {
                    let note = NoteLine(line), text = note.plain
                    guard text.count > 2, isColon(text.dropFirst().first) else { continue }
                    if text.hasPrefix("Q") {
                        question = (String(text.dropFirst(2)), note.times.first)
                    } else if text.hasPrefix("A"), let asked = question {
                        add(asked.text, String(text.dropFirst(2)), time: asked.time ?? note.times.first, english: false)
                        question = nil
                    }
                }
            }
        }
        return cards
    }

    private static func isColon(_ character: Character?) -> Bool { character == Character(":") || character == Character("：") }

    /// AI にカードを作らせる
    public static func prompt(for minutes: Minutes) -> Prompt {
        Prompt(
            system: "あなたは、授業の議事録から、復習用の一問一答を作る係です。議事録にないことは書きません。",
            user: """
                次は\(minutes.subject)の授業の議事録です。テストに出そうな大事なことを、一問一答にしてください。10問まで作ります。
                1問ごとに「Q: 問い」の行と「A: 答え」の行を書きます。答えは短く書きます。

                \(minutes.body.prefix(4000))
                """)
    }

    /// 「Q: … A: …」の答えをカードにする
    public static func cards(fromAnswer output: String, minutes: Minutes) -> [Card] {
        var cards: [Card] = [], question: String?
        for line in output.components(separatedBy: .newlines) {
            let text = NoteLine(line).plain
            if let match = text.firstMatch(of: #/^(?:Q|問)\s*[0-9]*\s*[:：.]\s*(.+)$/#) {
                question = String(match.1)
            } else if let match = text.firstMatch(of: #/^(?:A|答)\s*[0-9]*\s*[:：.]\s*(.+)$/#), let asked = question {
                let id = Card.id(minutesId: minutes.id, front: asked)
                if !cards.contains(where: { $0.id == id }) {
                    cards.append(Card(id: id, minutesId: minutes.id, subject: minutes.subject, front: asked, back: String(match.1)))
                }
                question = nil
            }
        }
        return cards
    }
}

/// 4 択の小テスト
public enum Quiz {
    public struct Question: Equatable, Identifiable, Sendable {
        public var card: Card
        public var choices: [String]
        public var id: String { card.id }
        public var answer: String { card.back }
    }

    /// cards から count 問を作る。ほかの答えは、同じ科目のほかのカードから選ぶ。
    public static func make(from cards: [Card], pool: [Card], count: Int = 10, seed: UInt64 = UInt64(Date().timeIntervalSince1970)) -> [Question] {
        func kind(_ card: Card) -> String { "\(card.subject)|\(card.isEnglish)" }
        let answers = Dictionary(grouping: pool, by: kind).mapValues { Set($0.map(\.back)).sorted() }
        var generator = Mixer(seed: seed), questions: [Question] = []
        for card in cards.shuffled(using: &generator) where questions.count < count {
            let wrong = (answers[kind(card)] ?? []).filter { $0 != card.back }.shuffled(using: &generator).prefix(3)
            guard wrong.count == 3 else { continue }
            questions.append(Question(card: card, choices: (Array(wrong) + [card.back]).shuffled(using: &generator)))
        }
        return questions
    }

    /// 決まった並びの乱数（同じ seed なら、同じ問題になる）
    struct Mixer: RandomNumberGenerator {
        private var state: UInt64
        init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }
    }

    public struct Accuracy: Equatable, Identifiable, Sendable {
        public var subject: String
        /// 0 から 1
        public var ratio: Double
        public var total: Int
        public var id: String { subject }
    }

    /// 科目ごとの、正しく答えた割合。苦手な科目から。
    public static func accuracy(_ results: [QuizResult]) -> [Accuracy] {
        Dictionary(grouping: results, by: \.subject).map { subject, list -> Accuracy in
            let total = list.reduce(0) { $0 + $1.total }, correct = list.reduce(0) { $0 + $1.correct }
            return Accuracy(subject: subject, ratio: total > 0 ? Double(correct) / Double(total) : 0, total: total)
        }.sorted { ($0.ratio, $0.subject) < ($1.ratio, $1.subject) }
    }
}

/// テストまでの日に、復習する授業を割り振る
public enum StudyPlanner {
    public static func plan(subject: String, exam: Day, from today: Day, minutes: [Minutes]) -> StudyPlan {
        let lessons = minutes.filter { $0.subject == subject && !MinutesDigest.isDigest($0.id) }.sorted { $0.date < $1.date }.map(\.id)
        // 前の日は、全体の見直しに使う
        let days = max(today.days(until: exam) - 1, 1)
        var steps = (0..<days).map { StudyPlan.Step(day: today.adding($0), minutes: []) }
        for (index, id) in lessons.enumerated() { steps[index * days / max(lessons.count, 1)].minutes.append(id) }
        steps.removeAll { $0.minutes.isEmpty }
        if today.days(until: exam) >= 1 { steps.append(StudyPlan.Step(day: exam.adding(-1), minutes: lessons)) }
        return StudyPlan(subject: subject, exam: exam, steps: steps)
    }
}

/// AI に聞く、言いかえさせる、答えを見てもらうための頼み方
public enum StudyPrompts {
    /// この授業について聞く
    public static func ask(_ question: String, minutes: Minutes, utterances: [Utterance]) -> Prompt {
        let related = related(question, in: utterances, limit: 30).map { "[\(Clock.text($0.start))] \($0.text)" }
        return Prompt(
            system: "あなたは、授業の内容について答える係です。議事録と文字起こしだけを根拠に、日本語で短く答えます。根拠の時刻を [分:秒] の形で付けます。分からない時は、分からないと答えます。",
            user: """
                \(minutes.subject)の授業「\(minutes.title)」についての質問です。

                議事録:
                \(minutes.body.prefix(3000))

                文字起こし（関係しそうな所）:
                \(related.joined(separator: "\n"))

                質問: \(question)
                """)
    }

    /// 全部の授業から探して答える
    public static func askAll(_ question: String, passages: [(lesson: String, lines: [String])]) -> Prompt {
        let text = passages.map { "## \($0.lesson)\n" + $0.lines.joined(separator: "\n") }.joined(separator: "\n\n")
        return Prompt(
            system: "あなたは、授業の記録から答えを探す係です。記録だけを根拠に、日本語で短く答えます。どの授業の何分かを、「（日付 科目 [分:秒]）」の形で必ず書きます。見つからない時は、見つからないと答えます。",
            user: "授業の記録:\n\(text)\n\n質問: \(question)")
    }

    /// 記述の答えを見る
    public static func grade(question: String, reference: String, answer: String) -> Prompt {
        Prompt(
            system: "あなたは、生徒の記述の答えを見る先生です。日本語で、やさしく、短く書きます。",
            user: """
                問い: \(question)
                正しい答えの例: \(reference)
                生徒の答え: \(answer)

                「〇」「△」「×」のどれかを最初の行に書き、次の行から、足りない言葉や直す所を 3 つまで書いてください。
                """)
    }

    /// 1 行をやさしく、またはくわしく言いかえる
    public static func explain(_ line: String, subject: String, easier: Bool) -> Prompt {
        Prompt(
            system: "あなたは、\(subject)の先生です。日本語で答えます。",
            user: easier
                ? "次の文を、小学生にも分かるやさしい言葉で、たとえを使って言いかえてください。\n\n\(line)"
                : "次の文を、理由や例も入れて、くわしく説明してください。\n\n\(line)")
    }

    /// 質問の言葉が多く出てくる授業。同じくらいなら、新しい方から。
    public static func lessons(for question: String, in minutes: [Minutes], limit: Int = 5) -> [Minutes] {
        let words = Set(Letters.runs(of: question).filter { $0.count >= 2 })
        let scored = minutes.map { item -> (minutes: Minutes, count: Int) in
            let text = [item.title, item.body, item.subject, item.date.label].joined(separator: "\n")
            return (minutes: item, count: words.filter { text.contains($0) }.count)
        }
        let found = scored.filter { $0.count > 0 }.sorted { ($0.count, $0.minutes.date) > ($1.count, $1.minutes.date) }
        return found.prefix(limit).map(\.minutes)
    }

    /// 質問の言葉が多く出てくる発言
    public static func related(_ question: String, in utterances: [Utterance], limit: Int) -> [Utterance] {
        let words = Set(Letters.runs(of: question).filter { $0.count >= 2 })
        let scored = utterances.filter { $0.aside != true }.map { utterance -> (Utterance, Int) in
            (utterance, words.filter { utterance.text.contains($0) }.count)
        }
        let chosen = scored.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.prefix(limit).map { $0.0 }
        return chosen.sorted { $0.start < $1.start }
    }
}

/// 議事録を読み上げる文
public enum Narration {
    public static func text(of minutes: Minutes) -> String {
        var lines = [minutes.title]
        for section in MinutesText.sections(of: minutes.body) where section.heading != SubjectTemplate.memo {
            if !section.heading.isEmpty { lines.append(section.heading) }
            for line in section.lines where !line.trimmingCharacters(in: .whitespaces).isEmpty && !MinutesText.isTableRow(line) {
                let text = MinutesText.withoutTimes(NoteLine(line).plain)
                lines.append(text)
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// 大事な所だけをつなげて聞くための、録音の区間
public enum Highlights {
    public static func segments(_ times: [Double], length: Double, before: Double = 3, after: Double = 20) -> [ClosedRange<Double>] {
        var segments: [ClosedRange<Double>] = []
        for time in times.sorted() {
            let start = max(0, time - before), end = min(length, time + after)
            guard start < end else { continue }
            if let last = segments.last, start <= last.upperBound {
                segments[segments.count - 1] = last.lowerBound...max(last.upperBound, end)
            } else {
                segments.append(start...end)
            }
        }
        return segments
    }
}
