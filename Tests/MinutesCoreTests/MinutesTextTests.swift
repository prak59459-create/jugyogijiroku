import Foundation
import Testing
@testable import MinutesCore

/// Samples には LFM3-1.7B が実際に書いた文章を入れている
@Suite struct MinutesTextTests {
    private let headings = SubjectTemplate.headings(for: "理科", in: SubjectTemplate.standard)

    @Test func usesOneOfTwoCopies() throws {
        let output = try sample("science-thinking.txt")
        #expect(MinutesText.isStartingOver(String(output.split(separator: "</think>").last ?? "")))
        let result = try MinutesText.parse(output, headings: headings, subject: "理科")
        #expect(result.title == "光の性質")
        let sections = MinutesText.sections(of: result.body)
        #expect(sections.map(\.heading) == headings)
        #expect(sections[0].lines.count == 7)
        #expect(result.body.components(separatedBy: "Snell").count == 2)
        #expect(HomeworkExtractor.items(in: result.body) == [
            .init(text: "ワークの24ページから26ページ", due: day("2027-04-19"), done: false),
            .init(text: "実験レポート", due: day("2027-04-16"), done: false),
        ])
    }

    @Test func replacesUselessTitles() throws {
        #expect(try MinutesText.parse(sample("science-fast.txt"), headings: headings, subject: "理科").title == "理科の授業")
        #expect(try MinutesText.parse(sample("history-thinking.txt"), headings: ["要点"], subject: "社会").title == "社会の授業")
    }

    @Test func readsTitleAtTheEnd() throws {
        let copy = "## 要点\n- A\n## 題名\n「光の性質」\n"
        let result = try MinutesText.parse("# 理科\n" + copy, headings: ["要点"], subject: "理科")
        #expect(result == .init(title: "光の性質", body: "## 要点\n\n- A"))
        #expect(!MinutesText.isStartingOver(copy))
        #expect(MinutesText.isStartingOver(copy + "\n" + "## 要点"))
        #expect(try MinutesText.parse(copy + copy, headings: ["要点"], subject: "理科") == result)
    }

    @Test func readsDueDateInSentence() throws {
        let result = try MinutesText.parse(sample("science-fast.txt"), headings: headings, subject: "理科")
        #expect(HomeworkExtractor.items(in: result.body).map(\.due) == [day("2027-04-19"), day("2027-04-16")])
    }

    @Test func ordersHeadingsAndKeepsExtras() throws {
        let output = "はい、作成します。\n```markdown\n# 題名\n## 次回\n- レンズ\n## まとめ\n- 追加\n## 要点\n- A\n- A\n```"
        let result = try MinutesText.parse(output, headings: ["要点", "次回", "AIの補足"], subject: "理科")
        #expect(result == .init(title: "題名", body: "## 要点\n\n- A\n\n## 次回\n\n- レンズ\n\n## まとめ\n\n- 追加\n\n## AIの補足\n\nなし"))
    }

    @Test func rejectsUnfinishedOutput() {
        #expect(throws: MinutesText.OutputError.unfinished) { try MinutesText.parse("<think>まだ", headings: ["要点"], subject: "理科") }
        #expect(throws: MinutesText.OutputError.empty) { try MinutesText.parse("# 題名\n## 要点", headings: ["要点"], subject: "理科") }
    }

    @Test func replacesMemo() {
        let body = "## 要点\n\n- A"
        let written = MinutesText.settingMemo(" 自分で書いた\n2行目 ", in: body)
        #expect(written == "## 要点\n\n- A\n\n## 自分のメモ\n\n自分で書いた\n2行目")
        #expect(MinutesText.memo(in: written) == "自分で書いた\n2行目")
        #expect(MinutesText.settingMemo("", in: written) == body)
    }
}

@Suite struct HomeworkExtractorTests {
    private func minutes(_ homework: String) -> Minutes {
        Minutes(id: "m1", date: day("2027-04-12"), period: 1, subject: "数学", title: "", body: "## 宿題\n\n\(homework)")
    }

    @Test func readsLines() {
        #expect(HomeworkExtractor.item("- [ ] ワーク p.3（期限: 2027-04-19）")?.due == day("2027-04-19"))
        #expect(HomeworkExtractor.item("- [ ] ワーク（期限: 不明）") == .init(text: "ワーク", due: nil, done: false))
        // どちらも実際にモデルが書いた行
        #expect(HomeworkExtractor.item("- [ ] 実験レポート、今週の金曜日（2027-04-16）まで出す。 [2027-04-16]")
            == .init(text: "実験レポート、今週の金曜日まで出す", due: day("2027-04-16"), done: false))
        #expect(HomeworkExtractor.item("- [ ] なし（期限: 不明）") == nil)
        #expect(HomeworkExtractor.item("- なし") == nil)
        #expect(HomeworkExtractor.item("なし") == nil)
    }

    @Test func keepsDoneAndManualItems() {
        let first = HomeworkExtractor.reconcile(minutes("- [ ] A（期限: 2027-04-19）\n- [ ] B"), with: [])
        #expect(first.save.map(\.text) == ["A", "B"] && first.remove.isEmpty)
        var existing = first.save
        existing[0].done = true
        existing.append(Homework(minutesId: "m1", subject: "数学", text: "手で足した"))
        // 作り直して A と B が消えても、終わった A と手で足したものは残す
        let second = HomeworkExtractor.reconcile(minutes("- [ ] C"), with: existing)
        #expect(second.save.map(\.text) == ["C"])
        #expect(second.remove == [existing[1].id])
        // 同じ内容ならそのまま
        let third = HomeworkExtractor.reconcile(minutes("- [ ] A（期限: 2027-04-19）\n- [ ] B"), with: existing)
        #expect(third.save.isEmpty && third.remove.isEmpty)
    }

    @Test func makesShortStableIDs() {
        let id = HomeworkExtractor.id(minutesId: UUID().uuidString, text: "長い宿題")
        #expect(id.count <= 64)
        #expect(HomeworkExtractor.id(minutesId: "a", text: "x") == HomeworkExtractor.id(minutesId: "a", text: "x"))
        #expect(HomeworkExtractor.id(minutesId: "a", text: "x") != HomeworkExtractor.id(minutesId: "a", text: "y"))
    }
}

@Suite struct PromptBuilderTests {
    @Test func putsInstructionsLast() throws {
        let lesson = Lesson(date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date())
        let transcript = Transcript(utterances: [Utterance(start: 0, end: 5, text: "始めます。")])
        let prompt = PromptBuilder.build(lesson: lesson, transcript: transcript, headings: ["要点", "宿題"], words: ["屈折"], nextLesson: nil)
        #expect(prompt.user.hasPrefix("""
            授業: 2027-04-12（月）2時間目 理科

            文字起こし:
            [00:00] 先生: 始めます。

            用語: 屈折

            見出し:
            ## 要点
            ## 宿題
            ## 題名

            この授業の議事録を書いてください。
            """))
    }

    @Test func groupsUtterancesAndMarks() {
        let lesson = Lesson(date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date(), marks: [70, 71])
        let transcript = Transcript(utterances: [
            Utterance(start: 0, end: 5, text: "始めます。"), Utterance(start: 10, end: 20, text: "光の話です。"),
            Utterance(start: 65, end: 75, text: "ここは大事。"), Utterance(start: 80, end: 85, speaker: .student, text: "質問です。"),
            Utterance(start: 90, end: 95, text: "宿題は明日まで。"),
        ])
        #expect(PromptBuilder.lines(lesson: lesson, transcript: transcript, nextLesson: nil) == [
            "[00:00] 先生: 始めます。光の話です。", "[01:05] 先生: ★ここは大事。", "[01:20] 生徒: 質問です。",
            "[01:30] 先生: 宿題は明日（2027-04-13）まで。",
        ])
    }
}
