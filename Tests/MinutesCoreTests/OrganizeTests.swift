import Foundation
import Testing
@testable import MinutesCore

/// 関係のある授業、用語の索引、学年、意味の近さ、聞いて答える
@Suite struct OrganizeTests {
    private let minutes = [
        Minutes(id: "a", date: day("2027-04-12"), period: 2, subject: "理科", title: "光の屈折", body: "## 要点\n\n- 光は水に入る時に屈折する。入射角と屈折角。\n\n## 宿題\n\n- [ ] ワーク 30ページ\n\n## 次回\n\n- 凸レンズ。分度器を持ってくる。"),
        Minutes(id: "b", date: day("2027-04-14"), period: 3, subject: "理科", title: "凸レンズ", body: "## 要点\n\n- 凸レンズで光が屈折して集まる。焦点と入射角。\n\n## テスト範囲\n\n- 中間テスト（2027-05-10）: 光の性質"),
        Minutes(id: "c", date: day("2027-04-13"), period: 1, subject: "数学", title: "一次関数", body: "## 要点\n\n- 一次関数の傾きと切片。"),
    ]

    @Test func findsRelatedLessons() {
        let related = RelatedLessons.related(to: minutes[0], in: minutes)
        #expect(related.map(\.id) == ["b"])
        #expect(related.first?.shared.contains("屈折") == true)
    }

    /// 録音の時刻、ページの番号、宿題の言葉だけが同じ授業は、関係があるとしない
    @Test func ignoresTimesAndNumbers() {
        let light = Minutes(id: "a", date: day("2027-04-12"), period: 2, subject: "理科", title: "光の性質", body: "## 要点\n\n- 光はまっすぐ進む。[28:40]\n\n## 宿題\n\n- [ ] ワークの24ページ [40:10]")
        let field = Minutes(id: "b", date: day("2027-04-12"), period: 1, subject: "社会", title: "墾田永年私財法", body: "## 要点\n\n- 743年に出た。[28:40][40:10]\n\n## 宿題\n\n- [ ] ワークの24ページ")
        #expect(RelatedLessons.related(to: light, in: [light, field]).isEmpty)
        #expect(RelatedLessons.terms(of: Minutes(id: "c", date: day("2027-04-12"), period: 1, subject: "数学", title: "2次関数のグラフ", body: "- 頂点は142ページ")) == ["2次関数", "グラフ", "頂点"])
    }

    /// 裏で探す方は、議事録が変わったら数え直す
    @Test func remembersTerms() async {
        let index = LessonIndex()
        #expect(await index.related(to: minutes[0], in: minutes) == RelatedLessons.related(to: minutes[0], in: minutes))
        var changed = minutes
        changed[2].body = "## 要点\n\n- 光の屈折と入射角のグラフ。"
        #expect(await index.related(to: minutes[0], in: changed).map(\.id).sorted() == ["b", "c"])
    }

    @Test func buildsTermIndex() {
        let index = TermIndex.build(terms: ["屈折", "焦点", "光合成", "x"], minutes: minutes)
        #expect(index.map(\.term).sorted() == ["屈折", "焦点"])
        #expect(index.first { $0.term == "屈折" }?.lessons == ["a", "b"])
    }

    @Test func knowsSchoolYear() {
        #expect(SchoolYear.start(of: day("2027-03-31")) == day("2026-04-01"))
        #expect(SchoolYear.start(of: day("2027-04-01")) == day("2027-04-01"))
        // 学年が始まって 30 日の間は、前の学年もしまわない
        #expect(SchoolYear.hiddenBefore(day("2027-04-10")) == nil)
        #expect(SchoolYear.hiddenBefore(day("2027-06-01")) == day("2027-04-01"))
    }

    /// 重なる言葉も、文を 1 度読むだけで全部見つける
    @Test func findsManyWords() {
        let finder = WordFinder(["屈折", "屈折角", "折角", "DNA", "屈折率", "光ファイバー", "屈折する光"]), text = "屈折角とDNAと光ファイバーと屈折"
        #expect(finder.words(in: text) == ["屈折", "屈折角", "折角", "DNA", "光ファイバー"])
        #expect(finder.words(in: "屈").isEmpty && finder.words(in: "").isEmpty && WordFinder([]).words(in: text).isEmpty)
    }

    @Test func comparesMeaning() throws {
        var pages: [String: MeaningSearch.Page] = [:]
        for index in 0..<20 {
            pages["\(index)"] = MeaningSearch.Page(body: "", lines: ["遠い行", "行\(index)"], vectors: [[0, 3], [index == 7 ? 2 : 0, 1]])
        }
        let page = try #require(pages["7"]), scores = page.scores(MeaningSearch.unit([5, 0]))
        #expect(scores.count == 2 && abs(scores[0]) < 0.01 && abs(scores[1] - 0.894) < 0.01)
        let found = MeaningSearch.best([5, 0], in: pages)
        #expect(found.map(\.id) == ["7"] && found.first?.line == "行7")
        // 数の列の長さが違うものは、比べない
        #expect(page.scores([1]).isEmpty && MeaningSearch.best([1, 0, 0], in: pages).isEmpty)
        // ファイルに書いて読んでも、変わらない
        let read = try PropertyListDecoder().decode(MeaningSearch.Page.self, from: PropertyListEncoder().encode(page))
        #expect(read == page)
        let note = Minutes(id: "n", date: day("2027-04-12"), period: 1, subject: "理科", title: "", body: "## 要点\n\n- **光**はまっすぐ進む。[02:40]\n- 短い\n\n## 自分のメモ\n\n班の実験は60度だった")
        #expect(MeaningSearch.lines(of: note) == ["光はまっすぐ進む。"])
    }

    @Test func parsesQuestions() {
        let subjects = ["国語", "理科", "数学"], wednesday = day("2027-04-14")
        let homework = QuickAnswer.parse("先週の理科の宿題なに", subjects: subjects, today: wednesday)
        #expect(homework.subject == "理科" && homework.kind == .homework && homework.range == day("2027-04-05")...day("2027-04-11"))
        let things = QuickAnswer.parse("明日の持ち物は？", subjects: subjects, today: wednesday)
        #expect(things.kind == .belongings && things.range == day("2027-04-15")...day("2027-04-15") && things.subject == nil)
        let exam = QuickAnswer.parse("来週の月曜の数学のテスト", subjects: subjects, today: wednesday)
        #expect(exam.kind == .exam && exam.range?.lowerBound == day("2027-04-19") && exam.subject == "数学")
        // 授業の内容は、この前のその曜日。持ち物は、次のその曜日。
        #expect(QuickAnswer.parse("月曜の理科なにやった", subjects: subjects, today: wednesday).range?.lowerBound == day("2027-04-12"))
        #expect(QuickAnswer.parse("月曜の持ち物", subjects: subjects, today: wednesday).range?.lowerBound == day("2027-04-19"))
        #expect(QuickAnswer.parse("4月2日の国語", subjects: subjects, today: wednesday).range?.lowerBound == day("2027-04-02"))
        #expect(QuickAnswer.parse("3日前の授業", subjects: subjects, today: wednesday).range?.lowerBound == day("2027-04-11"))
        #expect(QuickAnswer.parse("この前の理科", subjects: subjects, today: wednesday).latest)
        #expect(QuickAnswer.parse("今月の数学", subjects: subjects, today: wednesday).range == day("2027-04-01")...day("2027-04-30"))
    }

    @Test func answersQuestions() {
        let today = day("2027-04-19"), timetable = Timetable()
        let homework = [
            Homework(id: "h1", minutesId: "a", subject: "理科", text: "ワーク 30ページ", due: day("2027-04-16")),
            Homework(id: "h2", minutesId: nil, subject: "数学", text: "プリント", due: day("2027-04-21")),
        ]
        let asked = QuickAnswer.parse("先週の理科の宿題なに", subjects: ["理科", "数学"], today: today)
        let answer = QuickAnswer.answer(asked, homework: homework, minutes: minutes, timetable: timetable, today: today)
        #expect(answer.hasPrefix("先週の理科の宿題は1件です。") && answer.contains("ワーク 30ページ（4月16日（金）まで）"))
        let none = QuickAnswer.parse("昨日の国語の宿題", subjects: ["国語"], today: today)
        #expect(QuickAnswer.answer(none, homework: homework, minutes: minutes, timetable: timetable, today: today) == "昨日の国語の宿題は見つかりませんでした。")
        let latest = QuickAnswer.parse("この前の理科なにやった", subjects: ["理科"], today: today)
        let lesson = QuickAnswer.answer(latest, homework: homework, minutes: minutes, timetable: timetable, today: today)
        #expect(lesson.contains("凸レンズ") && lesson.contains("凸レンズで光が屈折して集まる。") && !lesson.contains("光の屈折"))
        let exam = QuickAnswer.answer(QuickAnswer.parse("理科のテストいつ", subjects: ["理科"], today: today), homework: [], minutes: minutes, timetable: timetable, today: today)
        #expect(exam.contains("5月10日") && exam.contains("あと21日"))
    }
}
