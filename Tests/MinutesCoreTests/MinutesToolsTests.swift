import Foundation
import Testing
@testable import MinutesCore

/// 議事録を書く AI のための道具
@Suite struct MinutesToolsTests {
    private var source: MinutesSource {
        MinutesSource(lesson: "2027-04-12（月）2時間目 理科", title: "文字起こし", lines: ["[00:00] 光の話です。"], words: [], schedule: [], headings: ["要点"])
    }

    @Test func asksForLengthAndWishes() {
        var source = source
        #expect(PromptBuilder.build(source) == PromptBuilder.build(source, for: .lfm3))
        let normal = PromptBuilder.build(source, for: .bonsai).user
        source.length = .short
        source.request = "図を多めに。"
        let short = PromptBuilder.build(source, for: .bonsai).user
        #expect(short.contains("全体を短くまとめてください") && short.contains("書き方の希望: 図を多めに。") && !normal.contains("書き方の希望"))
        #expect(PromptBuilder.build(source).user.hasSuffix("書き方の希望: 図を多めに。"))
        // 名前を伏せても、頼み方と長さは残る
        let masked = source.map { $0.replacingOccurrences(of: "図", with: "絵") }
        #expect(masked.length == .short && masked.request == "絵を多めに。")
        #expect(MinutesLength.normal.request == nil)
    }

    @Test func findsSourcesOfLines() {
        let utterances = [
            Utterance(start: 0, end: 5, text: "今日は光の反射を勉強します。"),
            Utterance(start: 160, end: 170, text: "入射角と反射角は等しいです。これを反射の法則と言います。"),
            Utterance(start: 300, end: 310, text: "宿題はワークの24ページです。"),
        ]
        #expect(SourceFinder.sources(for: "- 反射の法則 [02:45]", in: utterances).map(\.start) == [160])
        #expect(SourceFinder.sources(for: "- 入射角と反射角は等しい", in: utterances).first?.start == 160)
        #expect(SourceFinder.support(of: "- 入射角と反射角は等しい。[02:40]", in: utterances) > 0.8)
        #expect(SourceFinder.support(of: "- 光ファイバーは通信に使われている", in: utterances) < 0.3)
        // 短い行は、調べない
        #expect(SourceFinder.support(of: "- なし", in: utterances) == 1)
    }

    @Test func findsEmphasis() {
        let transcript = Transcript(utterances: [
            Utterance(start: 0, end: 5, text: "ここはテストに出します。"), Utterance(start: 10, end: 15, text: "これは大事なので覚えてください。"),
            Utterance(start: 20, end: 25, speaker: .student, text: "大事ですか。"), Utterance(start: 30, end: 35, text: "次に進みます。"),
        ], complete: true)
        let found = EmphasisFinder.find(in: transcript, marks: [Mark(31, .exam)])
        #expect(found.map(\.time) == [0, 10, 30] && found.map(\.kind) == [.exam, .important, .exam])
    }

    @Test func makesDigestPrompts() {
        let first = Minutes(id: "a", date: day("2027-04-12"), period: 2, subject: "理科", title: "光の反射", body: "## 要点\n\n- 反射の法則\n\n## 宿題\n\n- [ ] ワーク")
        let second = Minutes(id: "b", date: day("2027-04-19"), period: 2, subject: "理科", title: "光の屈折", body: "## 要点\n\n- 屈折\n\n## 重要語句\n\n- 屈折角: 角度")
        let essence = MinutesDigest.essence(of: first)
        #expect(essence.contains("反射の法則") && !essence.contains("ワーク"))
        let unit = MinutesDigest.unitPrompt([first, second], unit: "光の性質", subject: "理科")
        #expect(unit.user.contains("「光の性質」") && unit.user.contains("屈折角: 角度"))
        #expect(MinutesDigest.weekPrompt([first], subject: "理科").user.contains("光の反射"))
        #expect(MinutesDigest.connectionPrompt(previous: first, current: "- 屈折", subject: "理科").user.contains("前回（2027-04-12「光の反射」）"))
        #expect(MinutesDigest.isDigest(MinutesDigest.weekPrefix + "2027-04-12") && !MinutesDigest.isDigest("science1"))
        #expect(MinutesDigest.rewritten("## 要点\n\n- 新しい行\n- 次の行\n") == ["- 新しい行", "- 次の行"])
        let rewrite = MinutesDigest.rewritePrompt(heading: "要点", lines: ["- 反射"], request: "表にしてください。", subject: "理科", passages: ["[00:10] 反射です"])
        #expect(rewrite.user.contains("表にしてください。") && rewrite.user.contains("[00:10] 反射です"))
    }

    @Test func editsSectionsAndReadsTables() {
        let body = "## 要点\n\n- 反射\n\n## 宿題\n\nなし\n\n## 自分のメモ\n\nメモ"
        let replaced = MinutesText.replacing("要点", with: ["| 言葉 | 意味 |", "|---|---|", "| 反射 | はね返る |"], in: body)
        #expect(MinutesText.sections(of: replaced).first?.lines.count == 3)
        let added = MinutesText.replacing(SubjectTemplate.connection, with: ["前回から: 続き"], in: body, after: "要点")
        #expect(MinutesText.sections(of: added).map(\.heading) == ["要点", SubjectTemplate.connection, "宿題", "自分のメモ"])
        let atEnd = MinutesText.replacing("次回", with: ["凸レンズ"], in: body)
        #expect(MinutesText.sections(of: atEnd).map(\.heading) == ["要点", "宿題", "次回", "自分のメモ"])
        #expect(MinutesText.isTableRow("| a | b |") && !MinutesText.isTableRow("- a | b"))
        #expect(MinutesText.tableCells("| 言葉 | 意味 |") == ["言葉", "意味"] && MinutesText.tableCells("|---|:---:|") == nil)
        #expect(MinutesText.flow("- 原因 → 経過 → 結果") == ["原因", "経過", "結果"] && MinutesText.flow("A → B") == nil)
    }

    @Test func laysOutMath() {
        #expect(MathLayout.hasMath("y = 3/2 x") && !MathLayout.hasMath("光の反射"))
        #expect(MathLayout.pieces("y = (x+1)/2 + √3") == [.text("y = "), .fraction("x+1", "2"), .text(" + "), .root("3")])
        #expect(MathLayout.pieces("√(a+b)") == [.root("a+b")])
    }

    @Test func readsGeminiStream() throws {
        var reply = GeminiWriter.Reply()
        try reply.add(Data(#"{"candidates":[{"content":{"parts":[{"text":"考えています","thought":true}]}}]}"#.utf8))
        try reply.add(Data(###"{"candidates":[{"content":{"parts":[{"text":"## 要点\n"}]}}]}"###.utf8))
        #expect(reply.thinking == "考えています" && reply.answer == "## 要点\n" && !reply.isFinished)
        try reply.add(Data(#"{"candidates":[{"content":{"parts":[{"text":"- 反射"}]},"finishReason":"STOP"}]}"#.utf8))
        #expect(reply.isFinished && reply.answer == "## 要点\n- 反射")
        #expect(throws: CloudFailure.self) {
            var stopped = GeminiWriter.Reply()
            try stopped.add(Data(#"{"candidates":[{"finishReason":"MAX_TOKENS"}]}"#.utf8))
        }
    }
}

/// 比べるための議事録と、一部だけ AI が書き直した議事録を残す
@MainActor @Suite struct MinutesStoreTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    @Test func keepsAlternativeAndAILines() throws {
        let store = try LessonStore(documents: folder.url)
        try store.save(Lesson(id: "l1", date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        #expect(store.alternative("l1") == nil)
        try store.save(alternative: MinutesText.Generated(title: "光", body: "## 要点"), for: "l1")
        #expect(try LessonStore(documents: folder.url).alternative("l1")?.title == "光")
        try store.save(alternative: nil, for: "l1")
        #expect(store.alternative("l1") == nil)

        let library = try Library(documents: folder.url.appending(path: "Documents"), data: folder.url.appending(path: "Data"))
        var minutes = Minutes(id: "l1", date: day("2027-04-12"), period: 2, subject: "理科", title: "光", body: "## 要点\n\n- 反射")
        try library.save(minutes, byAI: true)
        minutes.body = "## 要点\n\n- 反射\n- 自分で足した行\n- AI が足した行"
        try library.save(minutes, addingAILines: ["- AI が足した行"])
        let lines = try #require(library.aiLines("l1"))
        #expect(lines.contains("- 反射") && lines.contains("- AI が足した行") && !lines.contains("- 自分で足した行"))
    }
}
