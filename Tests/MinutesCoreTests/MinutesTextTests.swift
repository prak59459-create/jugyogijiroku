import Foundation
import Testing
@testable import MinutesCore

/// Samples には、端末内のモデル（bonsai は Ternary Bonsai 2 9B、ほかは LFM3-1.7B）が実際に書いた文章を入れている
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
        #expect(try MinutesText.parse("## 要点\n- A\n## 題名\n- 今日の習った内容: **現在完了**", headings: ["要点"], subject: "英語").title == "現在完了")
        #expect(try MinutesText.parse("## 要点\n- A\n## 題名\n- 今日の現在完了・完了用法と `just`, `already`, `yet` の使い分け", headings: ["要点"], subject: "英語").title
            == "現在完了・完了用法と just, already, yet の使い分け")
        #expect(!MinutesText.isStartingOver(copy))
        #expect(MinutesText.isStartingOver(copy + "\n" + "## 要点"))
        #expect(try MinutesText.parse(copy + copy, headings: ["要点"], subject: "理科") == result)
    }

    @Test func writesFormulasInPlainText() throws {
        let headings = SubjectTemplate.headings(for: "数学", in: SubjectTemplate.standard)
        let result = try MinutesText.parse(sample("math-thinking.txt"), headings: headings, subject: "数学")
        #expect(result.title == "一次関数とは")
        #expect(!result.body.contains("\\"))
        #expect(result.body.contains("- **変化の割合**：Δy/Δx（分母が Δx、分子が Δy）。一次関数では一定でaに等しい。"))
        #expect(result.body.contains("- **一次関数**：y = a x + b、a, b ∈ R、a ≠ 0。"))
        #expect(HomeworkExtractor.items(in: result.body).map(\.due) == [day("2027-05-20"), day("2027-05-18")])
    }

    @Test func readsBonsai() throws {
        let headings = SubjectTemplate.headings(for: "数学", in: SubjectTemplate.standard), output = try sample("math-bonsai.txt")
        #expect(!MinutesText.isStartingOver(output))
        let result = try MinutesText.parse(output, headings: headings, subject: "数学")
        #expect(result.title == "一次関数の導入と変化の割合の理解")
        let sections = MinutesText.sections(of: result.body)
        #expect(sections.map(\.heading) == headings && sections.allSatisfy { !$0.lines.contains("なし") })
        #expect(sections[0].lines[1] == "- 比例は一次関数の特別な場合で、bが0のときになる。[07:35]")
        #expect(sections[1].lines.count == 1 && !sections[1].lines[0].hasPrefix("-"))
        #expect(HomeworkExtractor.items(in: result.body) == [
            .init(text: "ワークの38ページから41ページ", due: day("2027-05-20"), done: false),
            .init(text: "ノート", due: day("2027-05-18"), done: false),
        ])
    }

    @Test func removesNeedlessSpaces() {
        #expect(MinutesText.tidy("- x が 1 から 2 だと -3 になる。y=ax+b の形 [04:55]") == "- xが1から2だと -3になる。y=ax+bの形 [04:55]")
        #expect(MinutesText.tidy("Unit 3 の最初。just は have と過去分詞の間に入る") == "Unit 3の最初。just は have と過去分詞の間に入る")
        for text in ["- Q: 質問 A: 答え", "- [ ] ワーク p.3", "## 要点", "I have 3 pens. 光 と 影", " 3"] { #expect(MinutesText.tidy(text) == text) }
    }

    @Test func readsDueDateInSentence() throws {
        let result = try MinutesText.parse(sample("science-fast.txt"), headings: headings, subject: "理科")
        #expect(HomeworkExtractor.items(in: result.body).map(\.due) == [day("2027-04-19"), day("2027-04-16")])
    }

    /// どれも 9B のモデルが書いたもの
    @Test func addsCheckBoxesToHomework() throws {
        let output = "## 宿題\n- [ワークの35ページ]（期限：2027-06-17）\n- - ノート（期限：2027-05-18）\n- [2文の英作文]\n- [x] 音読 [10:00]\n  - 1日20回"
        #expect(try MinutesText.parse(output, headings: ["宿題"], subject: "英語").body
            == "## 宿題\n\n- [ ] ワークの35ページ（期限：2027-06-17）\n- [ ] ノート（期限：2027-05-18）\n- [ ] 2文の英作文\n- [x] 音読 [10:00]\n  - 1日20回")
    }

    @Test func keepsCheckBoxesOnlyInHomework() throws {
        let output = "## 宿題\n- - [ ] ワーク（期限: 不明）\n## テスト範囲\n- - [ ] 教科書 p.58\n  - [ ] 計算"
        let result = try MinutesText.parse(output, headings: ["宿題", "テスト範囲"], subject: "数学")
        #expect(result.body == "## 宿題\n\n- [ ] ワーク（期限: 不明）\n\n## テスト範囲\n\n- 教科書 p.58\n  - 計算")
    }

    @Test func writesNoneInOneWay() throws {
        let output = "## 宿題\n- - [ ] なし（期限: 不明）  \n## テスト範囲\n- 特になし。\n## 次回\n- 定規なしで書く"
        let result = try MinutesText.parse(output, headings: ["宿題", "テスト範囲", "次回"], subject: "社会")
        #expect(result.body == "## 宿題\n\nなし\n\n## テスト範囲\n\nなし\n\n## 次回\n\n- 定規なしで書く")
        let said = "## 宿題\n- [ ] 今日は宿題はありません。（期限: 不明）\n- [ ] 今日は、宿題はありません（期限: 不明）\n- [ ] 宿題は特にありません\n- - [ ] 宿題なし\n- 不明"
        #expect(try MinutesText.parse(said, headings: ["宿題"], subject: "社会").body == "## 宿題\n\nなし")
    }

    @Test func readsBrokenHeadings() throws {
        let output = "### ## 要点\n- A\n### ## まとめ\n- B\n### 宿題\n- [ ] C\n### 小見出し\n- D"
        let result = try MinutesText.parse(output, headings: ["要点", "宿題"], subject: "社会")
        #expect(result.body == "## 要点\n\n- A\n\n## 宿題\n\n- [ ] C\n### 小見出し\n- [ ] D\n\n## まとめ\n\n- B")
        #expect(MinutesText.isStartingOver("### ## 要点\n- A\n### ## 要点"))
    }

    @Test func removesStars() throws {
        let output = "## 要点\n- ★ 比例は一次関数の特別な場合。★ [07:35]\n## 宿題\n- [ ] ★ワーク"
        let result = try MinutesText.parse(output, headings: ["要点", "宿題"], subject: "数学")
        #expect(result.body == "## 要点\n\n- 比例は一次関数の特別な場合。 [07:35]\n\n## 宿題\n\n- [ ] ワーク")
    }

    @Test func putsAnswersOnTheirOwnLines() throws {
        let output = "## 質疑応答\n- Q: 何が違うのか？ A: 今につながっている。[12:25]\n- Q: だめか？\n  A: 使える。\n- A: 補足\n- なし"
        let result = try MinutesText.parse(output, headings: ["質疑応答"], subject: "英語")
        #expect(result.body == "## 質疑応答\n\n- Q: 何が違うのか？\n  - A: 今につながっている。[12:25]\n- Q: だめか？\n  - A: 使える。\n  - A: 補足")
    }

    /// どれも実際にモデルが書いたもの。例文や先生の説明は質問ではない。
    @Test func keepsOnlyQuestions() throws {
        let output = """
            ## 質疑応答
            - - Q: 疑問文で already を使ったらだめなんですか？
              A: 使えないわけじゃない（19:00）。
            - - Q: I have eat って書いた人が多いです。
              A: 過去分詞にしてください。
            - - Q: Has Ken left school yet?
              A: Has が前に出る（37:40）。
            - - Q: 先生：今日は現在完了の完了用法。今日やったのは...
              A: 今日の主題は3つの使い分け。
            - Q: 「王様はなんで許したんですか。」
              - A: 帰ってこないと思っているから。(36:12, 37:55)
            - Q: 「激怒した」と「怒った」の違い。
            - Q: 次はグラフをやります（定規と方眼ノート）。
            ## 宿題
            - [ ] ワークの35ページ（期限: 2027-06-17）
            - [ ] 次回：現在完了の3つ目「経験」
            """
        let result = try MinutesText.parse(output, headings: ["質疑応答", "宿題"], subject: "英語")
        #expect(result.body == """
            ## 質疑応答

            - Q: 疑問文で already を使ったらだめなんですか？
              - A: 使えないわけじゃない[19:00]。
            - Q: 「王様はなんで許したんですか。」
              - A: 帰ってこないと思っているから。[36:12][37:55]
            - Q: 「激怒した」と「怒った」の違い。

            ## 宿題

            - [ ] ワークの35ページ（期限: 2027-06-17）
            """)
        let none = "## 質疑応答\n- Q: She has already left home.\n  - A: 今もう家にいない。\n## 宿題\n- [ ] 次回：経験"
        #expect(try MinutesText.parse(none, headings: ["質疑応答", "宿題"], subject: "英語").body == "## 質疑応答\n\nなし\n\n## 宿題\n\nなし")
    }

    /// 題名の後に、いくつかの見出しだけをもう一度書くことがある
    @Test func stopsAfterTitle() throws {
        let copy = "## 要点\n- A\n## 宿題\n- [ ] ワーク\n- なし\n## 次回\nなし\n## AIの補足\n- B\n## 題名\n光の性質\n"
        #expect(!MinutesText.isStartingOver(copy))
        #expect(MinutesText.isStartingOver(copy + "\n## 宿"))
        #expect(!MinutesText.isStartingOver("## 題名\n光の性質\n\n## 要点"))
        let result = try MinutesText.parse(copy + "\n## AIの補足\n- C\n## 次回\n凸レンズ", headings: ["要点", "宿題", "次回", "AIの補足"], subject: "理科")
        #expect(result == .init(title: "光の性質", body: "## 要点\n\n- A\n\n## 宿題\n\n- [ ] ワーク\n\n## 次回\n\n凸レンズ\n\n## AIの補足\n\n- B"))
    }

    @Test func ordersHeadingsAndKeepsExtras() throws {
        let output = "はい、作成します。\n```markdown\n# 題名\n## 次回\n- レンズ\n---\n## まとめ\n- 追加\n## 要点\n- A\n- A\n```"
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

@Suite struct PlainMathTests {
    @Test func opensNestedFormulas() {
        #expect(PlainMath.convert(#"\(\displaystyle \frac{\Delta y}{\Delta x}\) は一定"#) == "Δy/Δx は一定")
        #expect(PlainMath.convert(#"\[ x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a} \]"#) == "x = (-b ± √(b² - 4ac))/2a")
        #expect(PlainMath.convert(#"$x^{10} + y^{-2} + x_1^2$ と $90^\circ$"#) == "x¹⁰ + y⁻² + x₁² と 90°")
        #expect(PlainMath.convert(#"$\mathrm{H_2O}$ と \(\sin \theta \neq 1\)"#) == "H₂O と sin θ ≠ 1")
        #expect(PlainMath.convert(#"縦 \times 横、\frac{1}{2}"#) == "縦 × 横、1/2")
    }

    @Test func turnsSpokenFractionsAround() {
        #expect(PlainMath.fractions(in: "yイコールx分の6。3分の9で、3。") == "yイコール6/x。9/3で、3。")
        #expect(PlainMath.fractions(in: "2分の1x足す3なら、変化の割合は2分の1です") == "(1/2)x足す3なら、変化の割合は1/2です")
        #expect(PlainMath.fractions(in: "5分の休憩と、10分のテスト") == "5分の休憩と、10分のテスト")
        #expect(PlainMath.fractions(in: "2万5000分の1の地図") == "2万5000分の1の地図")
    }

    @Test func leavesOtherTextAlone() {
        for text in ["$20 と $30", #"改行は \n と書く"#, "y = x^2、user_name", "代金は$5"] {
            #expect(PlainMath.convert(text) == text)
        }
    }
}

@Suite struct HomeworkExtractorTests {
    private func minutes(_ homework: String) -> Minutes {
        Minutes(id: "m1", date: day("2027-04-12"), period: 1, subject: "数学", title: "", body: "## 宿題\n\n\(homework)")
    }

    @Test func readsLines() {
        #expect(HomeworkExtractor.item("- [ ] ワーク p.3（期限: 2027-04-19）")?.due == day("2027-04-19"))
        #expect(HomeworkExtractor.item("- [ ] **ワーク**（期限: 不明）") == .init(text: "ワーク", due: nil, done: false))
        // 実際にモデルが書いた行
        #expect(HomeworkExtractor.item("- [ ] 実験レポート、今週の金曜日（2027-04-16）まで出す。 [2027-04-16]")
            == .init(text: "実験レポート、今週の金曜日まで出す", due: day("2027-04-16"), done: false))
        #expect(HomeworkExtractor.item("- [ ] ワーク38ページから41ページを次の授業（2027-05-20）までにやってきて、丸つけまで自分でやる。 [44:40]")
            == .init(text: "ワーク38ページから41ページを次の授業までにやってきて、丸つけまで自分でやる", due: day("2027-05-20"), done: false))
        #expect(HomeworkExtractor.item("- [ ] 線を引く。期限: 2027-09-20（来週の月曜日）[40:05]") == .init(text: "線を引く", due: day("2027-09-20"), done: false))
        #expect(HomeworkExtractor.item("- [ ] ワークの24ページから26ページを集める（来週月曜日：2027-04-19）") == .init(text: "ワークの24ページから26ページを集める", due: day("2027-04-19"), done: false))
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
        let prompt = PromptBuilder.build(PromptBuilder.source(
            lesson: lesson, transcript: transcript, headings: ["要点", "宿題"], words: ["屈折"], nextLesson: nil))
        #expect(prompt.user.hasPrefix("""
            授業: 2027-04-12（月）2時間目 理科

            文字起こし（先生と生徒の声が混ざっている）:
            [00:00] 始めます。

            用語: 屈折

            見出し:
            ## 要点
            ## 宿題
            ## 題名

            この授業の議事録を書いてください。
            """))
    }

    /// 9B のモデルには、見出しごとの書き方を伝える。自分で足した見出しには書き方がない。
    @Test func guidesEachHeading() {
        var source = MinutesSource(
            lesson: "理科", title: "文字起こし", lines: ["[00:00] 始めます。"], words: [], schedule: [], headings: ["要点", "公式・法則", "ひとこと", "宿題"])
        let prompt = PromptBuilder.build(source, for: .bonsai)
        #expect(prompt.user.contains("見出し:\n## 要点\n## 公式・法則\n## ひとこと\n## 宿題\n## 題名\n\nこの授業の議事録を1回だけ書いてください。"))
        let ways = prompt.user.components(separatedBy: "\n").filter { $0.hasPrefix("- ") }
        #expect(ways.map { $0.prefix { $0 != Character(":") } } == ["- 要点", "- 公式・法則", "- 宿題", "- 題名"])
        #expect(prompt.thinking.isEmpty && !prompt.user.contains("日付が決まっている"))
        source.schedule = ["- 宿題（期限: 2027-04-19）: ワーク"]
        #expect(PromptBuilder.build(source, for: .bonsai).user.contains("日付が決まっている宿題とテスト:\n- 宿題（期限: 2027-04-19）: ワーク\n\n見出し:"))
        #expect(PromptBuilder.build(source, for: .lfm3) == PromptBuilder.build(source))
        let standard = Set(SubjectTemplate.standard.flatMap { SubjectTemplate.headings(for: $0.subject, in: SubjectTemplate.standard) })
        source.headings = standard.sorted()
        let guided = PromptBuilder.build(source, for: .bonsai).user
        #expect(standard.allSatisfy { guided.contains("\n- \($0): ") })
    }

    @Test func groupsUtterancesAndMarks() {
        let lesson = Lesson(date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date(), marks: [Mark(70), Mark(71)])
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

    /// 一度に送れない AI のために分けても、行は減らず、順番も変わらない
    @Test func splitsLongLessons() {
        let lines = (0..<200).map { "[\(Clock.text(Double($0) * 15))] " + String(repeating: "光", count: 20 + $0 * 7 % 60) }
        let source = MinutesSource(lesson: "理科", title: "文字起こし", lines: lines, words: ["屈折"], schedule: [], headings: ["要点"])
        for length in [500, 2000, 3500, 100_000] {
            let parts = source.split(within: length)
            #expect(parts.flatMap(\.lines) == lines)
            #expect(parts.allSatisfy { part in part.lines.reduce(0) { $0 + $1.count + 1 } <= length })
        }
        let parts = source.split(within: 4500)
        #expect(parts.map(\.title) == ["文字起こし（3つに分けたうちの1つ目）", "文字起こし（3つに分けたうちの2つ目）", "文字起こし（3つに分けたうちの3つ目）"])
        let prompt = PromptBuilder.extract(parts[1], length: 900)
        #expect(prompt.user.contains("用語: 屈折") && prompt.user.contains("習った内容は、10行までにまとめる") && !prompt.user.contains("見出し"))
        #expect(source.map { $0.replacingOccurrences(of: "光", with: "影") }.lines.allSatisfy { !$0.contains("光") })
    }
}
