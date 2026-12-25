import Foundation
import MinutesEngine

/// 今ある授業から数える、続いた日数、よく出た言葉、先生の口ぐせ
public enum Records {
    public struct Streak: Equatable, Sendable {
        public var current = 0
        public var longest = 0
    }

    public struct Word: Equatable, Identifiable, Sendable {
        public var text: String
        public var count: Int

        public init(text: String, count: Int) {
            self.text = text
            self.count = count
        }
        public var id: String { text }
    }

    // MARK: 続いた日数

    /// 授業のある日に続けて録った日数。授業のない日は数えず、途切れたことにもしない。今日はまだ録っていなくてもよい。
    public static func streak(_ recorded: Set<Day>, timetable: Timetable, until today: Day) -> Streak {
        guard var day = recorded.min() else { return Streak() }
        var streak = Streak()
        while day <= today {
            if recorded.contains(day) {
                streak.current += 1
                streak.longest = max(streak.longest, streak.current)
            } else if day != today, hasClass(on: day, timetable) {
                streak.current = 0
            }
            day = day.adding(1)
        }
        return streak
    }

    static func hasClass(on day: Day, _ timetable: Timetable) -> Bool {
        // 時間割がない時は、平日に授業があるとみなす
        if timetable.isEmpty { return (2...6).contains(day.weekday) && timetable.holiday(on: day) == nil }
        return !timetable.slots(on: day).isEmpty
    }

    // MARK: 言葉

    /// 授業でなくてもよく出る言葉
    private static let everyday: Set<String> = Set([
        "授業 先生 生徒 今日 明日 昨日 今週 来週 先週 今年 去年 来年 今回 次回 前回 今度 時間 時計 最初 最後 途中 全部 全員 全体 一番 一回 一度",
        "二回 三回 場合 部分 自分 自身 相手 皆 皆様 人 人達 所 方 物 事 形 感じ 言葉 名前 意味 理由 結果 方法 関係 状態 必要 大事 大切 重要",
        "普通 本当 結構 一緒 以上 以下 以外 以前 以降 最近 現在 当時 番号 黒板 宿題 教室 机 席 確認 説明 質問 答 答え 問題 教科書 ノート プリント",
        "ページ 練習 復習 予習 テスト 試験 提出 配布 準備 休憩 休 話 上 下 中 前 後 左 右 次 何 何人 何回 何番 一 二 三 四 五 六 七 八 九 十 少 多",
        "大丈夫 簡単 難 残念 有名 色々 様々 時 日 年 月 週 分 秒 点 線 数 手 目 口 一応 多分 絶対 勿論 是非 結局 実際 例 例題 感 的",
    ].flatMap { $0.split(separator: " ").map { String($0) } })

    /// よく出た用語。多い順。
    public static func words(in texts: [String], limit: Int = 30) -> [Word] {
        var counts: [String: Int] = [:]
        for text in texts {
            for run in Letters.runs(of: text) where isTerm(run) { counts[run, default: 0] += 1 }
        }
        return ranking(counts, atLeast: 2, limit: limit)
    }

    /// 授業の用語らしい言葉か
    static func isTerm(_ run: String) -> Bool {
        guard run.count >= 2, let first = run.first, !first.isNumber, !everyday.contains(run), !TermExtractor.common.contains(run) else { return false }
        return !run.allSatisfy { $0.isNumber || $0.isPunctuation }
    }

    private static let sentenceEnds: Set<Character> = Set("。？！?!")
    private static let commas: Set<Character> = Set("、,")

    /// 話し始めと話し終わりに、よく言う言葉。多い順。
    public static func habits(in utterances: [Utterance], limit: Int = 12) -> [Word] {
        var counts: [String: Int] = [:], ends: [String: Int] = [:]
        for utterance in utterances where utterance.speaker == .teacher && utterance.aside != true {
            for sentence in (utterance.full ?? utterance.text).split(whereSeparator: { sentenceEnds.contains($0) }) {
                let parts = sentence.split(whereSeparator: { commas.contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }
                // 「はい、」「じゃあ、」
                for part in parts.dropLast() where (2...10).contains(part.count) && part.allSatisfy({ Letters.isHiragana($0) || Letters.isKatakana($0) }) {
                    counts["\(part)、", default: 0] += 1
                }
                // 「〜ということです」「〜わけですね」。どこから言い回しになるかは分からないので、長さを変えて数える。
                let tail = Array((parts.last ?? "").suffix(9)), start = (tail.lastIndex { !Letters.isHiragana($0) } ?? -1) + 1
                let end = String(tail[start...])
                if end.count >= 4 {
                    for length in 4...end.count { ends[String(end.suffix(length)), default: 0] += 1 }
                }
            }
        }
        // 重なるものは、長くてよく出るものだけを残す
        var kept: [String] = []
        func score(_ end: String) -> Int { (ends[end] ?? 0) * (end.count - 2) }
        for end in ends.filter({ $0.value >= 3 }).keys.sorted(by: { (score($0), $1) > (score($1), $0) }) {
            if !kept.contains(where: { $0.hasSuffix(end) || end.hasSuffix($0) }) { kept.append(end) }
        }
        for end in kept { counts["…\(end)"] = ends[end] }
        return ranking(counts, atLeast: 3, limit: limit)
    }

    private static func ranking(_ counts: [String: Int], atLeast least: Int, limit: Int) -> [Word] {
        let words = counts.filter { $0.value >= least }.map { Word(text: $0.key, count: $0.value) }
        return Array(words.sorted { ($0.count, $1.text) > ($1.count, $0.text) }.prefix(limit))
    }
}

/// 1 週間に習ったことを 1 枚にまとめた新聞。AI は使わず、できている議事録から作る。
public struct Newspaper: Equatable, Sendable {
    public struct Article: Equatable, Identifiable, Sendable {
        public var subject: String
        /// その科目でいちばん要点の多い授業の題名
        public var headline: String
        /// 「4月12日（月） 光の性質」
        public var lessons: [String]
        public var points: [String]
        public var id: String { subject }
    }

    /// その週の月曜日
    public var monday: Day
    /// 第何号か。初めて授業を録った週を第 1 号とする。
    public var number: Int
    public var articles: [Article]
    public var homework: [String]
    public var exams: [String]
    public var words: [Records.Word]
    public var lessonCount: Int
    public var seconds: Double

    /// その週に議事録がなければ nil
    public static func make(week day: Day, minutes: [Minutes], lessons: [Lesson], homework: [Homework]) -> Newspaper? {
        let monday = Timetable.monday(of: day), sunday = monday.adding(6), week = monday...sunday
        let ours = minutes.filter { week.contains($0.date) && !MinutesDigest.isDigest($0.id) && $0.conflictOf == nil }
            .sorted { ($0.date, $0.period ?? 0) < ($1.date, $1.period ?? 0) }
        guard !ours.isEmpty else { return nil }
        let points = ours.map { item -> (minutes: Minutes, points: [String]) in
            let lines = MinutesText.sections(of: item.body).first { $0.heading == SubjectTemplate.keyPoints }?.lines ?? []
            return (item, lines.map { NoteLine($0).plain }.filter { !$0.isEmpty })
        }
        var subjects: [String] = []
        for item in ours where !subjects.contains(item.subject) { subjects.append(item.subject) }
        let articles = subjects.map { subject -> Article in
            let mine = points.filter { $0.minutes.subject == subject }
            let top = mine.max { $0.points.count < $1.points.count }
            return Article(
                subject: subject, headline: top?.minutes.title ?? "", lessons: mine.map { "\($0.minutes.date.label) \($0.minutes.title)" },
                points: Array(mine.flatMap { $0.points.prefix(max(2, 6 / mine.count)) }.prefix(6)))
        }
        let recorded = lessons.filter { week.contains($0.date) }
        let first = minutes.filter { !MinutesDigest.isDigest($0.id) }.map(\.date).min() ?? monday
        let number = Timetable.monday(of: first).days(until: monday) / 7 + 1
        let next = homework.filter { !$0.done && ($0.due ?? monday.adding(-1)) >= monday }.sorted { ($0.due ?? monday, $0.id) < ($1.due ?? monday, $1.id) }
        return Newspaper(
            monday: monday, number: max(1, number),
            // 記事の長いものから並べる
            articles: articles.sorted { $0.points.count > $1.points.count },
            homework: next.prefix(6).map { "\($0.due?.label ?? "")まで \($0.subject) \($0.text)" },
            exams: ExamDates.upcoming(ours, from: monday).prefix(4).map { "\($0.day.label) \($0.subject) \($0.text)" },
            words: Records.words(in: ours.map(\.body), limit: 8), lessonCount: ours.count, seconds: recorded.reduce(0) { $0 + $1.duration })
    }

    /// その前の、議事録のある週
    public static func weeks(_ minutes: [Minutes]) -> [Day] {
        Array(Set(minutes.filter { !MinutesDigest.isDigest($0.id) }.map { Timetable.monday(of: $0.date) })).sorted(by: >)
    }
}

/// 学期
public struct SchoolTerm: Equatable, Hashable, Identifiable, Sendable {
    /// 1 から 3
    public var number: Int
    public var start: Day
    public var end: Day

    public var id: String { start.description }
    public var label: String { "\(number == 3 ? start.year - 1 : start.year)年度 \(number)学期" }

    /// その日のある学期。4〜7月、8〜12月、1〜3月で分ける。
    init(containing day: Day) {
        number = day.month < 4 ? 3 : day.month < 8 ? 1 : 2
        let first = [4, 8, 1][number - 1], last = [7, 12, 3][number - 1]
        start = Day(String(format: "%04d-%02d-01", day.year, first)) ?? day
        let next = last == 12 ? String(format: "%04d-01-01", day.year + 1) : String(format: "%04d-%02d-01", day.year, last + 1)
        end = (Day(next) ?? day).adding(-1)
    }
}

/// 学期の終わりのふりかえり
public struct TermReview: Equatable, Sendable {
    public struct Subject: Equatable, Identifiable, Sendable {
        public var name: String
        public var lessons: Int
        public var seconds: Double
        public var id: String { name }
    }

    public var term: SchoolTerm
    public var lessonCount = 0
    public var seconds: Double = 0
    public var days = 0
    public var streak = 0
    public var subjects: [Subject] = []
    /// 議事録の文字の数
    public var letters = 0
    /// 作ったカードと、次に出すまで 1 週間以上空くまで覚えたカード
    public var cards = 0
    public var learned = 0
    public var homework = 0
    public var homeworkDone = 0
    public var words: [Records.Word] = []

    public static func make(_ term: SchoolTerm, minutes: [Minutes], lessons: [Lesson], cards: [Card], homework: [Homework], timetable: Timetable, today: Day) -> TermReview {
        let range = term.start...term.end
        let ours = minutes.filter { range.contains($0.date) && !MinutesDigest.isDigest($0.id) }
        let recorded = lessons.filter { range.contains($0.date) }
        let ids = Set(ours.map(\.id)), mine = cards.filter { ids.contains($0.minutesId) }
        let tasks = homework.filter { $0.due.map { range.contains($0) } ?? false }
        let days = Set(recorded.map(\.date))
        var review = TermReview(term: term)
        review.lessonCount = Set(ours.map(\.id) + recorded.map(\.id)).count
        review.seconds = recorded.reduce(0) { $0 + $1.duration }
        review.days = days.count
        review.streak = Records.streak(days, timetable: timetable, until: min(term.end, today)).longest
        let names = Set(ours.map(\.subject) + recorded.map(\.subject))
        review.subjects = names.map { name -> Subject in
            let mine = recorded.filter { $0.subject == name }
            let count = Set(mine.map(\.id) + ours.filter { $0.subject == name }.map(\.id)).count
            return Subject(name: name, lessons: count, seconds: mine.reduce(0) { $0 + $1.duration })
        }
        .sorted { ($0.lessons, $1.name) > ($1.lessons, $0.name) }
        review.letters = ours.reduce(0) { $0 + $1.body.count }
        review.cards = mine.count
        review.learned = mine.filter { $0.interval >= 7 }.count
        review.homework = tasks.count
        review.homeworkDone = tasks.filter(\.done).count
        review.words = Records.words(in: ours.map(\.body), limit: 12)
        return review
    }

    /// 授業のある学期。新しい順。
    public static func terms(_ days: [Day]) -> [SchoolTerm] {
        var terms: [SchoolTerm] = []
        for day in days.sorted(by: >) {
            let term = SchoolTerm(containing: day)
            if !terms.contains(term) { terms.append(term) }
        }
        return terms
    }
}
