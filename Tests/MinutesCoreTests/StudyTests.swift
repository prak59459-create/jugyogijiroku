import Foundation
import Testing
@testable import MinutesCore

/// 勉強の道具
@Suite struct StudyTests {
    private let minutes = Minutes(
        id: "science1", date: day("2027-04-12"), period: 2, subject: "理科", title: "光の性質",
        body: """
            ## 要点

            - 入射角と反射角は等しい。[05:30]

            ## 重要語句

            - **反射の法則**: 入射角と反射角が等しいこと [05:30]
            - 屈折: 光が境目で折れ曲がること
            - なし

            ## 質疑応答

            - Q: でこぼこした物でも同じ角度で反射するんですか。[09:20]
              - A: 一つ一つの光は法則どおりに反射する。
            """)

    @Test func makesCardsFromMinutes() {
        let cards = CardMaker.cards(from: minutes)
        #expect(cards.map(\.front) == ["反射の法則", "屈折", "でこぼこした物でも同じ角度で反射するんですか。"])
        #expect(cards.first?.back == "入射角と反射角が等しいこと" && cards.first?.time == 330)
        #expect(cards.last?.back == "一つ一つの光は法則どおりに反射する。" && cards.last?.time == 560)
        // 何度作っても同じ id
        #expect(CardMaker.cards(from: minutes).map(\.id) == cards.map(\.id))
        let made = CardMaker.cards(fromAnswer: "**Q:** 光が曲がることを何と言う？\n**A:** 屈折\n\nQ1. 入射角と等しいのは？\nA1. 反射角", minutes: minutes)
        #expect(made.map(\.front) == ["光が曲がることを何と言う？", "入射角と等しいのは？"] && made.map(\.back) == ["屈折", "反射角"])
        #expect(CardMaker.prompt(for: minutes).user.contains("Q: 問い"))
    }

    @Test func spacesReviews() {
        let today = day("2027-04-12")
        var card = Card(id: "c", minutesId: "m", subject: "理科", front: "屈折", back: "曲がること")
        #expect(card.isDue(on: today))
        card.review(.good, on: today)
        #expect(card.interval == 1 && card.due == day("2027-04-13") && !card.isDue(on: today))
        card.review(.good, on: day("2027-04-13"))
        #expect(card.interval == 3)
        card.review(.good, on: day("2027-04-16"))
        #expect(card.interval == 8)
        // 間違えると、すぐにまた出し、覚えやすさも下がる
        card.review(.again, on: day("2027-04-24"))
        #expect(card.interval == 0 && card.isWrong && card.mistakes == 1 && card.ease < 2.5 && card.isDue(on: day("2027-04-24")))
        card.review(.easy, on: day("2027-04-24"))
        #expect(card.interval == 3 && !card.isWrong)
    }

    /// 前に答えたカードは全部、新しいカードは新しい授業から決めた数まで出す
    @Test func choosesCardsForToday() {
        let today = day("2027-04-20"), dates = ["old": day("2027-04-12"), "new": day("2027-04-19")]
        var cards = (0..<3).map { Card(id: "old\($0)", minutesId: "old", subject: "理科", front: "\($0)", back: "", time: Double(30 - $0)) }
        cards += (0..<3).map { Card(id: "new\($0)", minutesId: "new", subject: "理科", front: "\($0)", back: "", time: Double(30 - $0)) }
        func chosen(_ limit: Int) -> [String] { ReviewPlan.today(cards, dates: dates, on: today, new: limit).map(\.id) }
        #expect(chosen(4) == ["new2", "new1", "new0", "old2"])
        // 前に答えたカードを、先に出す
        cards[0].review(.good, on: day("2027-04-15"))
        cards[1].review(.good, on: day("2027-04-13"))
        #expect(chosen(1) == ["old1", "old0", "new2"])
        // 今日はじめて答えた分は、数に入れる
        cards[5].review(.easy, on: today)
        #expect(cards[5].begun == today && chosen(1) == ["old1", "old0"] && chosen(2) == ["old1", "old0", "new1"])
        // 「もう一度」のカードは、今日のうちにまた出す
        cards[4].review(.again, on: today)
        #expect(chosen(2) == ["old1", "old0", "new1"])
        cards[4].review(.good, on: today)
        #expect(chosen(2) == ["old1", "old0"])
    }

    @Test func makesQuizzes() {
        let pool = (1...6).map { Card(id: "c\($0)", minutesId: "m", subject: "理科", front: "問い\($0)", back: "答え\($0)") }
            + [Card(id: "e", minutesId: "m", subject: "英語", front: "light", back: "光", isEnglish: true)]
        let science = pool.filter { $0.subject == "理科" }
        let questions = Quiz.make(from: science, pool: pool, count: 5, seed: 7)
        #expect(questions.count == 5)
        for question in questions {
            #expect(question.choices.count == 4 && question.choices.contains(question.answer) && Set(question.choices).count == 4)
            #expect(question.choices.allSatisfy { $0.hasPrefix("答え") })
        }
        // 同じ seed なら同じ問題
        #expect(Quiz.make(from: science, pool: pool, count: 5, seed: 7) == questions)
        // 選びを作れない問題は出さない
        #expect(Quiz.make(from: pool.filter(\.isEnglish), pool: pool, count: 5, seed: 7).isEmpty)
        let accuracy = Quiz.accuracy([
            QuizResult(date: day("2027-04-12"), subject: "理科", total: 10, correct: 9), QuizResult(date: day("2027-04-13"), subject: "英語", total: 10, correct: 4),
            QuizResult(date: day("2027-04-14"), subject: "理科", total: 10, correct: 7),
        ])
        #expect(accuracy.map(\.subject) == ["英語", "理科"] && accuracy.last?.ratio == 0.8 && accuracy.last?.total == 20)
    }

    @Test func plansStudyDays() {
        let lessons = (0..<4).map { Minutes(id: "l\($0)", date: day("2027-04-01").adding($0 * 7), period: 1, subject: "理科", title: "第\($0)回", body: "") }
        let plan = StudyPlanner.plan(subject: "理科", exam: day("2027-05-10"), from: day("2027-05-04"), minutes: lessons)
        #expect(plan.steps.flatMap(\.minutes).filter { $0 != "" }.count == 8)
        #expect(plan.steps.last?.day == day("2027-05-09") && plan.steps.last?.minutes.count == 4)
        #expect(plan.steps.allSatisfy { $0.day >= day("2027-05-04") && $0.day < day("2027-05-10") })
    }

    @Test func mergesStudyData() {
        var mine = StudyData(), other = StudyData()
        var card = Card(id: "c", minutesId: "m", subject: "理科", front: "a", back: "b")
        mine.cards["c"] = card
        card.review(.good, on: day("2027-04-12"))
        other.cards["c"] = card
        other.cards["d"] = Card(id: "d", minutesId: "m", subject: "理科", front: "c", back: "d")
        other.results = [QuizResult(date: day("2027-04-12"), subject: "理科", total: 3, correct: 2)]
        mine.merge(other)
        #expect(mine.cards["c"]?.reviews == 1 && mine.cards.count == 2 && mine.results.count == 1)
        mine.merge(other)
        #expect(mine.results.count == 1)
    }

    /// 質問の言葉が多い授業から選び、同じなら新しい方を先にする
    @Test func choosesLessonsToRead() {
        func lesson(_ id: String, _ date: String, _ subject: String, _ body: String) -> Minutes {
            Minutes(id: id, date: day(date), period: 1, subject: subject, title: "", body: body)
        }
        let all = [
            lesson("a", "2027-04-12", "理科", "- 光の屈折"), lesson("b", "2027-04-14", "理科", "- 凸レンズ"),
            lesson("c", "2027-04-13", "社会", "- 荘園"), lesson("d", "2027-04-15", "理科", "- 音の速さ"),
        ]
        #expect(StudyPrompts.lessons(for: "理科の屈折とは", in: all).map(\.id) == ["a", "d", "b"])
        #expect(StudyPrompts.lessons(for: "理科の屈折とは", in: all, limit: 1).map(\.id) == ["a"])
        #expect(StudyPrompts.lessons(for: "関数", in: all).isEmpty)
    }

    @Test func preparesPromptsAndPlayback() {
        let utterances = [Utterance(start: 0, end: 5, text: "今日は屈折です。"), Utterance(start: 30, end: 35, text: "反射の話をします。")]
        #expect(StudyPrompts.related("屈折とは何ですか", in: utterances, limit: 5).map(\.start) == [0])
        #expect(StudyPrompts.ask("屈折とは", minutes: minutes, utterances: utterances).user.contains("[00:00] 今日は屈折です。"))
        #expect(StudyPrompts.askAll("宿題は", passages: [(lesson: "2027-04-12 理科", lines: ["宿題はワーク"])]).user.contains("## 2027-04-12 理科"))
        #expect(StudyPrompts.grade(question: "屈折とは", reference: "折れ曲がること", answer: "曲がる").user.contains("生徒の答え: 曲がる"))
        #expect(StudyPrompts.explain("屈折", subject: "理科", easier: true).user.contains("やさしい言葉"))
        let narration = Narration.text(of: minutes)
        #expect(narration.hasPrefix("光の性質\n要点\n入射角と反射角は等しい。") && !narration.contains("[05:30]") && !narration.contains("**"))
        #expect(Highlights.segments([100, 110, 300], length: 310) == [97...130, 297...310])
        #expect(Highlights.segments([], length: 100).isEmpty)
    }
}

@MainActor @Suite struct StudyStoreTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    @Test func keepsStudyData() throws {
        let store = StudyStore(data: folder.url)
        let card = Card(id: "c", minutesId: "m", subject: "理科", front: "a", back: "b")
        #expect(try store.add([card, card]) == 1)
        #expect(try store.add([card]) == 0)
        try store.change { $0.cards["c"]?.review(.good, on: day("2027-04-12")) }
        let again = StudyStore(data: folder.url)
        #expect(again.data.cards["c"]?.reviews == 1)
        #expect(again.data.cards.values.map { $0.isDue(on: day("2027-04-12")) } == [false] && again.data.cards.values.map { $0.isDue(on: day("2027-04-13")) } == [true])
    }

    /// 答えは後で裏で書く。その前にほかの変更があれば、一緒に書く。
    @Test func writesAnswersLater() async throws {
        let store = StudyStore(data: folder.url), today = day("2027-04-12")
        try store.add(["a", "b"].map { Card(id: $0, minutesId: "m", subject: "理科", front: $0, back: "") })
        let changes = Log<Int>()
        store.onChange = { changes.add(1) }
        store.answer("a", .good, on: today)
        #expect(store.data.cards["a"]?.reviews == 1 && changes.values.isEmpty)
        await store.writeAnswers()
        #expect(StudyStore(data: folder.url).data.cards["a"]?.reviews == 1 && changes.values.count == 1)
        store.answer("b", .good, on: today)
        try store.change { $0.results.append(QuizResult(date: today, subject: "理科", total: 1, correct: 1)) }
        let again = StudyStore(data: folder.url).data
        #expect(again.cards["b"]?.reviews == 1 && again.results.count == 1)
        // もう書いてあるので、何もしない
        await store.writeAnswers()
        #expect(changes.values.count == 2)
    }
}
