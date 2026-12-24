import Foundation
import Testing
@testable import MinutesCore

/// 1 年分（1200 回）の授業がたまっても、待たせないか。
/// Swift Playground と同じ、速くする前のビルドで測る。試験をする Mac は iPad より遅いので、上限はゆるくしてある。
@MainActor @Suite(.serialized) struct YearTests {
    private nonisolated static let subjects = ["国語", "数学", "理科", "社会", "英語", "情報・専門"]

    /// 1 日 6 回を 200 日分
    private nonisolated static let year: [Minutes] = {
        let first = day("2027-04-05")
        let words = ["屈折", "反射", "関数", "荘園", "助動詞", "配列", "電流", "細胞", "三平方", "幕府", "比喩", "変数", "圧力", "鎖国", "漢文", "回路", "酸化", "条約", "短歌", "確率"]
        return (0..<1200).map { index -> Minutes in
            let date = first.adding(index / 6 / 5 * 7 + index / 6 % 5), subject = subjects[index % 6]
            func word(_ step: Int) -> String { words[(index * 7 + step * 3) % words.count] }
            var lines = ["## 要点", ""]
            for step in 0..<8 { lines.append("- **\(word(step))**は、\(word(step + 1))の時に大きくなる。教科書の\(index % 90 + step)ページの図と比べて、違いを説明できるようにする。[\(10 + step):\(10 + step)]") }
            lines += ["", "## 授業の流れ", "", "前回の\(word(2))を復習してから、\(word(3))の実験をした。班ごとに結果を表にまとめ、最後に\(word(4))の話を聞いた。[02:10]"]
            lines += ["", "## 重要語句", ""]
            for step in 0..<6 { lines.append("- \(word(step))\(index)の\(step): \(word(step + 5))が起きる時の、\(word(step + 6))の大きさのこと [\(20 + step):05]") }
            lines += ["", "## 質疑応答", "", "- Q: \(word(7))\(index)はなぜ起きますか。", "  - A: \(word(8))があるからです。[31:20]"]
            lines += ["", "## 宿題", "", "- [ ] ワークの\(index % 100)ページ（期限: \(date.adding(7))）[45:10]"]
            lines += ["", "## テスト範囲", "", index % 30 == 0 ? "- 期末テスト（\(date.adding(20))）: 教科書の\(index % 90)ページまで [46:00]" : "- なし"]
            lines += ["", "## 次回", "", "- \(word(9))の続き。定規を持ってくる。[47:00]"]
            return Minutes(id: "lesson-\(index)", date: date, period: index % 6 + 1, subject: subject, title: "\(word(0))と\(word(1))", body: lines.joined(separator: "\n"))
        }
    }()

    private let clock = ContinuousClock()

    /// かかった時間を書き出して、上限と比べる
    private func measure<T>(_ name: String, under limit: Double, _ work: () async throws -> T) async rethrows -> T {
        let start = clock.now
        let value = try await work()
        let time = start.duration(to: clock.now), seconds = Double(time.components.seconds) + Double(time.components.attoseconds) / 1e18
        print("1 年分: \(name) \(Int(seconds * 1000)) ミリ秒")
        #expect(seconds < limit, "\(name)に時間がかかりすぎる")
        return value
    }

    @Test func startsQuickly() async throws {
        let folder = try TemporaryFolder(), documents = folder.url.appending(path: "Documents"), data = folder.url.appending(path: "Data")
        let place = documents.appending(path: "Minutes")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        for item in Self.year { try Data(MarkdownFile.text(for: item).utf8).write(to: place.appending(path: MarkdownFile.name(for: item))) }
        let library = try await measure("議事録を読む", under: 6) { try Library(documents: documents, data: data) }
        #expect(library.minutes.count == 1200 && library.unreadable.isEmpty)
        var item = Self.year[0]
        item.title = "直した"
        try await measure("議事録を 1 つ直す", under: 0.5) { try library.save(item) }
    }

    /// 文字起こしは、1 授業 400 行。ファイルは 300 授業分だけ作る。
    @Test func readsRecordingsQuickly() async throws {
        let folder = try TemporaryFolder(), place = folder.url.appending(path: "Recordings")
        let utterances = (0..<400).map { step -> Utterance in
            Utterance(start: Double(step) * 7, end: Double(step) * 7 + 6, speaker: .teacher, text: "それでは次に、教科書の図を見ながら、さっきの実験の結果がどうなったかを確かめていきましょう。")
        }
        let plain = try JSONEncoder().encode(Transcript(utterances: utterances, complete: true))
        let special = try JSONEncoder().encode(Transcript(utterances: utterances + [Utterance(start: 2900, end: 2905, text: "これを墾田永年私財法と言います。")], complete: true))
        var files: [(id: String, url: URL)] = []
        for (index, item) in Self.year.enumerated() {
            let home = place.appending(path: item.id)
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            try JSONFile.write(Lesson(id: item.id, date: item.date, period: item.period, subject: item.subject, startedAt: item.date.date, duration: 3000), to: home.appending(path: "lesson.json"))
            guard index < 300 else { continue }
            files.append((id: item.id, url: home.appending(path: "transcript.json")))
            try (index % 100 == 7 ? special : plain).write(to: home.appending(path: "transcript.json"))
        }
        let store = try await measure("録音の一覧を読む", under: 6) { try LessonStore(documents: folder.url) }
        #expect(store.lessons.count == 1200)
        let hits = await measure("300 授業の文字起こしから探す", under: 3) { Search.find(["墾田永年私財法"], inFiles: files) }
        #expect(hits.keys.sorted() == ["lesson-107", "lesson-207", "lesson-7"] && hits["lesson-7"]?.time == 2900)
        // start は、ファイルの項目の名前にもある
        let latin = await measure("300 授業の文字起こしから英字を探す", under: 5) { ["DNA", "start"].flatMap { Search.find([$0], inFiles: files).keys } }
        #expect(latin.isEmpty)
        let common = await measure("300 授業の文字起こしから、よく出る言葉を探す", under: 30) { Search.find(["教科書"], inFiles: files) }
        #expect(common.count == 300)
    }

    @Test func gathersInBackground() async {
        let index = LessonIndex(), all = Self.year
        let exams = await measure("テストの日を探す", under: 5) { await index.exams(in: all) }
        #expect(exams.count == 40)
        // 2 回目は、覚えているものを使う
        let sameExams = await measure("テストの日を探す（2 回目）", under: 0.3) { await index.exams(in: all) }
        #expect(sameExams == exams)
        let related = await measure("関係のある授業を探す", under: 30) { await index.related(to: all[0], in: all) }
        let sameRelated = await measure("関係のある授業を探す（2 回目）", under: 1.5) { await index.related(to: all[0], in: all) }
        #expect(!related.isEmpty && sameRelated == related)
        let cards = await measure("カードを作る", under: 15) { await index.cards(in: all) }
        let sameCards = await measure("カードを作る（2 回目）", under: 0.3) { await index.cards(in: all) }
        #expect(cards.count == 1200 * 7 && sameCards.count == cards.count)
        let library = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        let hits = await measure("言葉を探す", under: 3) { Search.find(["屈折"], in: library) }
        #expect(!hits.isEmpty)
        let vectors: [[Float]] = (0..<25).map { line in (0..<512).map { Float(sin(Double((line + 2) * $0))) } }
        let page = MeaningSearch.Page(body: "", lines: (0..<25).map { "\($0)" }, vectors: vectors)
        let pages = Dictionary(uniqueKeysWithValues: all.map { ($0.id, page) })
        let near = await measure("意味の近い行を探す", under: 1) { MeaningSearch.best(vectors[3], in: pages) }
        #expect(near.count == 10 && near.allSatisfy { $0.line == "3" })
    }

    @Test func reviewsCardsQuickly() async throws {
        let folder = try TemporaryFolder(), store = StudyStore(data: folder.url)
        let cards = Self.year.flatMap(CardMaker.cards(from:)), today = day("2028-03-01")
        try await measure("カードを足す", under: 3) { _ = try store.add(cards) }
        await measure("カードに答える", under: 0.1) { store.answer(cards[0].id, .good, on: today) }
        await measure("答えを裏で書く", under: 3) { await store.writeAnswers() }
        let dates = Dictionary(uniqueKeysWithValues: Self.year.map { ($0.id, $0.date) })
        let chosen = await measure("今日のカードを選ぶ", under: 0.5) { ReviewPlan.today(Array(store.data.cards.values), dates: dates, on: today, new: 20) }
        #expect(chosen.count == 19 && chosen.allSatisfy { $0.minutesId >= "lesson-119" })
        let questions = await measure("小テストを作る", under: 0.5) { Quiz.make(from: cards, pool: cards) }
        #expect(questions.count == 10)
        // 1 年の終わりには、ほとんどのカードに日付が付いている
        try store.change { data in for id in data.cards.keys { data.cards[id]?.review(.good, on: today) } }
        let again = await measure("カードを読む", under: 3) { StudyStore(data: folder.url) }
        #expect(again.data == store.data && again.data.cards[cards[0].id]?.reviews == 2)
    }

    /// 1 学期や 1 週間のまとめは、開いた時に作る
    @Test func reviewsTermQuickly() async throws {
        let all = Self.year, lessons = all.map { Lesson(id: $0.id, date: $0.date, period: $0.period, subject: $0.subject, startedAt: $0.date.date, duration: 3000) }
        let terms = TermReview.terms(all.map(\.date)), term = try #require(terms.first)
        _ = await measure("学期のふりかえり", under: 3) {
            TermReview.make(term, minutes: all, lessons: lessons, cards: [], homework: [], timetable: Timetable(), today: day("2028-03-01"))
        }
        let paper = await measure("授業新聞", under: 2) { Newspaper.make(week: day("2027-04-12"), minutes: all, lessons: lessons, homework: []) }
        #expect(paper?.lessonCount == 30)
        let words = all.flatMap(CardMaker.cards(from:)).map(\.front)
        let index = await measure("用語の索引", under: 10) { TermIndex.build(terms: words, minutes: all) }
        #expect(index.count == words.count)
    }
}
