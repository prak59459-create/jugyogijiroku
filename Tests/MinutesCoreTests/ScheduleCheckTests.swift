import Foundation
import Testing
@testable import MinutesCore

@Suite struct ScheduleCheckTests {
    /// 2027-09-14 は火曜。次の授業は木曜。
    private func passages(_ lines: (Double, String)..., on date: String = "2027-09-14", next: String? = "2027-09-16") -> [PromptBuilder.Passage] {
        let lesson = Lesson(date: day(date), period: 2, subject: "国語", startedAt: Date())
        let transcript = Transcript(utterances: lines.map { Utterance(start: $0.0, end: $0.0 + 50, text: $0.1) }, complete: true)
        return PromptBuilder.passages(lesson: lesson, transcript: transcript, nextLesson: next.map(day))
    }

    private func body(_ homework: String, _ exam: String) -> String { "## 宿題\n\n\(homework)\n\n## テスト範囲\n\n\(exam)" }

    private var japanese: [PromptBuilder.Passage] {
        passages(
            (2405, "はい、宿題です。続きの部分、教科書の212ページまでを読んで、メロスの気持ちが変わったところに線を引いてきてください。これは次の授業までです。それから漢字の書き取り、さっきの4つを10回ずつ、漢字ノートに書いて、来週の月曜日に提出してください。"),
            (2465, "漢字の小テストは来週の水曜日です。範囲は漢字ドリルの14番から17番。中間テストの範囲には「走れメロス」全部が入ります。日にちは10月7日です。色ペンを3色持ってきてください。"))
    }

    @Test func findsWhereDatesAreSaid() {
        #expect(ScheduleCheck.notices(in: japanese) == [
            .init(text: "続きの部分、教科書の212ページまでを読んで、メロスの気持ちが変わったところに線を引いてきてください。これは次の授業までです",
                  day: day("2027-09-16"), time: 2405, asks: true, isExam: false),
            .init(text: "漢字の書き取り、さっきの4つを10回ずつ、漢字ノートに書いて、来週の月曜日に提出してください",
                  day: day("2027-09-20"), time: 2405, asks: true, isExam: false),
            .init(text: "漢字の小テストは来週の水曜日です。範囲は漢字ドリルの14番から17番", day: day("2027-09-22"), time: 2465, asks: false, isExam: true),
            .init(text: "中間テストの範囲には「走れメロス」全部が入ります。日にちは10月7日です", day: day("2027-10-07"), time: 2465, asks: false, isExam: true),
        ])
    }

    @Test func findsRangeAroundTests() {
        let english = passages(
            (2920, "期末テストの範囲がもう出てます。Unit 3 の最初から Unit 4 の Part 2 まで、教科書だと38ページから57ページです。テストは7月2日です。"),
            on: "2027-06-15", next: nil)
        #expect(ScheduleCheck.notices(in: english) == [
            .init(text: "Unit 3 の最初から Unit 4 の Part 2 まで、教科書だと38ページから57ページです。テストは7月2日です",
                  day: day("2027-07-02"), time: 2920, asks: false, isExam: true),
        ])
    }

    @Test func showsScheduleInPrompt() {
        let lesson = Lesson(date: day("2027-05-17"), period: 3, subject: "数学", startedAt: Date())
        let transcript = Transcript(utterances: [
            Utterance(start: 60, end: 70, text: "5月10日のテストを返します。"),
            Utterance(start: 2680, end: 2700, text: "宿題です。ワークの38ページ、これを次の授業までにやってきてください。来週の火曜日に小テストをします。範囲は58ページから63ページ。"),
        ])
        let prompt = PromptBuilder.build(PromptBuilder.source(
            lesson: lesson, transcript: transcript, headings: ["宿題"], words: [], nextLesson: day("2027-05-20")))
        #expect(prompt.user.contains("""
            日付が決まっている宿題とテスト:
            - 宿題（期限: 2027-05-20）: ワークの38ページ、これを次の授業までにやってきてください
            - テスト（2027-05-25）: 来週の火曜日に小テストをします。範囲は58ページから63ページ

            見出し:
            """))
        #expect(prompt.user.contains("- 宿題には、「日付が決まっている宿題とテスト」の宿題と、ほかに先生が出した宿題を、"))
    }

    /// 実際にモデルが書いた宿題とテスト範囲
    @Test func correctsDatesAndAddsWhatIsMissing() {
        let written = body(
            """
            - [ ] 教科書の196ページ「走れメロス」1時間目を読み、メロスの気持ちが変わった部分に線を引く。期限: 2027-09-20（来週の月曜日）[40:05]
            - [ ] 漢字の小テスト：範囲は漢字ドリルの14番から17番、中間テストは「走れメロス」全部。日付: 2027-10-07（10月7日）[41:05]
            """,
            "- 中間テスト：2027-10-07、範囲は「走れメロス」全部")
        #expect(ScheduleCheck.correct(written, passages: japanese, on: day("2027-09-14")) == body(
            """
            - [ ] 教科書の196ページ「走れメロス」1時間目を読み、メロスの気持ちが変わった部分に線を引く（期限: 2027-09-16）[40:05]
            - [ ] 漢字の書き取り、さっきの4つを10回ずつ、漢字ノートに書いて、来週の月曜日に提出してください（期限: 2027-09-20）[40:05]
            """,
            """
            - 中間テスト：2027-10-07、範囲は「走れメロス」全部
            - 漢字の小テストは来週の水曜日です。範囲は漢字ドリルの14番から17番（2027-09-22）[41:05]
            """))
    }

    /// 1 つの宿題と、それを集める日を、2 つの宿題に分けて書いたもの
    @Test func joinsLinesThatOnlySayWhen() {
        let science = passages((2610, "宿題です。ワークの24ページから26ページ、来週の月曜日に集めます。"), on: "2027-04-12", next: "2027-04-15")
        let written = body("- [ ] ワークの24ページから26ページ（期限：2027-04-19）\n- [ ] 来週の月曜日（2027-04-19）に集める", "なし")
        #expect(ScheduleCheck.correct(written, passages: science, on: day("2027-04-12")) == body("- [ ] ワークの24ページから26ページ（期限：2027-04-19）", "なし"))
        #expect(HomeworkExtractor.isOnlyDeadline("来週の月曜日に集める") && HomeworkExtractor.isOnlyDeadline("4月19日までに提出する"))
        #expect(!HomeworkExtractor.isOnlyDeadline("ノートを提出する") && !HomeworkExtractor.isOnlyDeadline("ワーク"))
    }

    @Test func leavesCorrectLinesAlone() {
        let written = body(
            """
            - [ ] 教科書の212ページまで読んで線を引く（期限: 2027-09-16）[40:05]
            - [ ] 漢字の書き取り4つを10回ずつ（期限: 2027-09-20）
            - [ ] 音読（期限: 不明）
            """,
            "- 漢字の小テスト（2027-09-22）: 漢字ドリル14番から17番\n- 中間テスト（2027-10-07）: 「走れメロス」全部")
        #expect(ScheduleCheck.correct(written, passages: japanese, on: day("2027-09-14")) == written)
        #expect(ScheduleCheck.correct("## 要点\n\n- A", passages: japanese, on: day("2027-09-14")) == "## 要点\n\n- A")
    }

    @Test func movesTestsOutOfHomework() {
        let history = passages((2730, "今日は宿題はありません。来週の木曜に小テストをします。範囲は44ページから49ページ。"), on: "2027-05-13", next: nil)
        #expect(ScheduleCheck.correct(body("- [ ] 小テスト（期限: 2027-05-20）", "なし"), passages: history, on: day("2027-05-13"))
            == body("なし", "- 小テスト（2027-05-20）"))
        let joined = "- [ ] 今日は宿題はありません。来週の木曜日（2027-05-20）に小テストをします。範囲は教科書の44ページから49ページです。（期限: 2027-05-20）[45:30]"
        #expect(ScheduleCheck.correct(body(joined, "なし"), passages: history, on: day("2027-05-13"))
            == body("なし", "- 来週の木曜日に小テストをします。範囲は教科書の44ページから49ページです（2027-05-20）[45:30]"))
        #expect(ScheduleCheck.correct(body("なし", "なし"), passages: history, on: day("2027-05-13"))
            == body("なし", "- 来週の木曜に小テストをします。範囲は44ページから49ページ（2027-05-20）[45:30]"))
    }

    @Test func removesDatesNobodySaid() {
        let math = passages((2680, "ワークを集めるのは20日です。レポートは月末までに出してください。"), on: "2027-05-17", next: nil)
        #expect(ScheduleCheck.correct(
            body("- [ ] ワーク（期限: 2027-05-20）\n- [ ] レポート（期限: 2027-05-17）", "- 期末テスト（2027-05-17）: 全部"), passages: math, on: day("2027-05-17"))
            == body("- [ ] ワーク（期限: 2027-05-20）\n- [ ] レポート（期限: 不明）", "- 期末テスト: 全部"))
    }

    @Test func understandsShortSentences() {
        let math = passages((2680, "はい、宿題です。ワーク38ページから41ページ、次の授業まで。音読カードは明日まで。来週の月曜日は体育祭なので授業はありません。"), on: "2027-05-17", next: "2027-05-20")
        #expect(ScheduleCheck.correct(body("- [ ] ワーク38〜41ページ（期限: 2027-05-24）", "なし"), passages: math, on: day("2027-05-17"))
            == body("- [ ] ワーク38〜41ページ（期限: 2027-05-20）[44:40]\n- [ ] 音読カードは明日まで（期限: 2027-05-18）[44:40]", "なし"))
    }

    @Test func ignoresStoriesAndPastTests() {
        let history = passages(
            (600, "7月14日、民衆は武器を集めてバスティーユ牢獄をおそいました。戦いは次の年まで続きました。"),
            (900, "6月10日のテストを返します。来週の月曜日までにテスト直しを出してください。"), on: "2027-06-30", next: nil)
        #expect(ScheduleCheck.correct(body("なし", "なし"), passages: history, on: day("2027-06-30"))
            == body("- [ ] 来週の月曜日までにテスト直しを出してください（期限: 2027-07-05）[15:00]", "なし"))
    }
}
