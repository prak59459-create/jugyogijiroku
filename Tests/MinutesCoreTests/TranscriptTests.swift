import Foundation
import Testing
@testable import MinutesCore

/// 文字起こしを直す道具
@Suite struct TranscriptTests {
    @Test func findsDifferences() {
        let changes = TextDiff.changes(from: "光の靴説を調べる", to: "光の屈折を調べる")
        #expect(changes.map(\.old) == ["靴説"] && changes.map(\.new) == ["屈折"])
        #expect(changes.first?.place == 2..<4 && changes.first?.newPlace == 2..<4)
        #expect(TextDiff.changes(from: "同じ", to: "同じ").isEmpty)
        #expect(TextDiff.changes(from: "", to: "新しい").map(\.new) == ["新しい"])
        #expect(TextDiff.similarity("abc", "abc") == 1 && TextDiff.similarity("abc", "xyz") == 0)
        #expect(TextDiff.similarity("反射の法則", "反射の方則") > 0.7)
    }

    @Test func learnsCorrectedWords() {
        // 言葉の途中だけを直しても、言葉全体を覚える
        #expect(GlossaryLearner.pairs(from: "入射角と反射核は等しい", to: "入射角と反射角は等しい") == [.init(word: "反射角", misheard: "反射核")])
        // 1 文字の語は覚えない
        #expect(GlossaryLearner.pairs(from: "これはかい", to: "これは貝").isEmpty)
        // ひらがなだけの短い聞き間違いは、ほかの所を壊すので、直す語としては覚えない
        #expect(GlossaryLearner.pairs(from: "ここでかき", to: "ここで夏期") == [.init(word: "夏期", misheard: nil)])
        // ひらがなの言い回しを直しただけなら、覚えない
        #expect(GlossaryLearner.pairs(from: "そうですね", to: "そうですよ").isEmpty)

        var glossary = Glossary()
        #expect(glossary.learn(from: "光の靴説を調べる", to: "光の屈折を調べる", subject: "理科") == ["屈折"])
        #expect(glossary.entries.map(\.word) == ["屈折"] && glossary.entries.first?.misheard == ["靴説"] && glossary.entries.first?.subject == "理科")
        #expect(glossary.correct("靴説した", subject: "理科") == "屈折した")
        // もう覚えている語には、聞き間違いだけを足す
        #expect(glossary.learn(from: "光の苦説", to: "光の屈折", subject: "理科") == ["屈折"])
        #expect(glossary.entries.count == 1 && glossary.entries.first?.misheard == ["靴説", "苦説"])
        #expect(glossary.add(["屈折", "反射"], subject: "理科") == 1)
    }

    @Test func extractsTermsFromContents() {
        let text = """
            第1章 光と音
            1.1 光の反射と屈折 ……… 12
            (2) 凸レンズのはたらき
            ③ 音の大きさと振動数
            章末問題
            """
        #expect(TermExtractor.terms(in: text) == ["反射", "屈折", "凸レンズ", "振動数", "章末問題"])
        #expect(TermExtractor.terms(in: "反射と屈折", known: ["反射"]) == ["屈折"])
        #expect(Letters.runs(of: "・カタカナ・ーと漢字A1") == ["カタカナ・ー", "漢字A1"])
        #expect(SchoolTerms.groups.allSatisfy { !$0.words.isEmpty && Set($0.words).count == $0.words.count })
    }

    @Test func headsTopics() {
        var utterances: [Utterance] = []
        let first = ["反射の法則を調べます。", "入射角と反射角は等しいです。", "鏡で反射を見ましょう。", "法線から角度を測ります。"]
        let second = ["次に、屈折です。", "水の中で光が屈折します。", "屈折角は入射角より小さいです。", "ストローが屈折で曲がって見えます。"]
        for (index, text) in (Array(repeating: first, count: 4).flatMap { $0 } + Array(repeating: second, count: 4).flatMap { $0 }).enumerated() {
            utterances.append(Utterance(start: Double(index) * 25, end: Double(index) * 25 + 20, text: text))
        }
        let topics = TopicSplitter.topics(in: utterances)
        #expect(topics.count == 2, "\(topics)")
        #expect(topics.first?.start == 0 && topics.first?.title.contains("反射") == true)
        #expect(topics.last.map { abs($0.start - 400) <= 50 } == true && topics.last?.title.contains("屈折") == true)
        // 短い授業は分けない
        #expect(TopicSplitter.topics(in: Array(utterances.prefix(4))).count == 1)
        #expect(TopicSplitter.topics(in: []).isEmpty)
    }

    @Test func findsClassicalTexts() {
        #expect(!Reading.romaji("春はあけぼの").isEmpty)
        #expect(Reading.romaji(kana: "はるはあけぼの") == "haruhaakebono")
        let heard = [
            Utterance(start: 0, end: 5, text: "では読みます。"),
            Utterance(start: 5, end: 12, text: "ぎおんしょうじゃのかねのこえ、しょぎょうむじょうのひびきあり。"),
            Utterance(start: 12, end: 20, text: "つれづれなるままに日暮らし硯に向かいて"),
        ]
        let fixed = ClassicalTexts.apply(to: heard)
        #expect(fixed[0].text == "では読みます。" && fixed[0].original == nil)
        #expect(fixed[1].text == "祇園精舎の鐘の声、諸行無常の響きあり。" && fixed[1].original == heard[1].text)
        #expect(fixed[2].text.hasPrefix("つれづれなるままに、日暮らし、硯にむかひて、"))
    }

    @Test func fixesWithAnswer() {
        var utterances = [
            Utterance(start: 0, end: 1, text: "光の靴説を調べます", full: "えー、光の靴説を調べます"),
            Utterance(start: 1, end: 2, text: "はい"),
            Utterance(start: 2, end: 3, text: "教科書を開いて"),
        ]
        let prompt = TranscriptFixer.prompt(for: utterances[0..<3], subject: "理科", words: ["屈折"])
        #expect(prompt.user.contains("1: 光の靴説を調べます") && prompt.user.contains("屈折"))
        // 大きく変えた行と、範囲の外の番号は使わない
        let changed = TranscriptFixer.apply("1: 光の屈折を調べます\n2: 全く別の長い文に書き換えました\n9: ほか", to: &utterances, from: 0, count: 3)
        #expect(changed == [0])
        #expect(utterances[0].text == "光の屈折を調べます" && utterances[0].original == "光の靴説を調べます")
        #expect(utterances[0].full == "えー、光の屈折を調べます")
        #expect(utterances[1].text == "はい" && utterances[1].original == nil)
    }

    @Test func comparesTwoWays() {
        let utterances = [Utterance(start: 0, end: 4, text: "光の屈折です。"), Utterance(start: 4, end: 8, text: "反射の法則です。")]
        let attached = TranscriptComparer.attach([
            .init(start: 0.2, end: 3.8, text: "光の靴説です"), .init(start: 4.1, end: 7.9, text: "反射の法則です"),
        ], to: utterances)
        #expect(attached[0].other == "光の靴説です" && attached[1].other == nil)
    }

    @Test func findsEnglishSentences() {
        let utterances = [
            Utterance(start: 0, end: 1, text: "ディス イズ ア ペン。"), Utterance(start: 1, end: 2, text: "これはペンです。"), Utterance(start: 2, end: 3, text: "アイ"),
        ]
        #expect(EnglishSpans.candidates(in: utterances) == [0])
        #expect(EnglishSpans.accepts("This is a pen.", for: "ディス イズ ア ペン"))
        #expect(!EnglishSpans.accepts("あ", for: "ア"))
    }

    @Test func keepsNewFieldsOfTranscripts() throws {
        var transcript = Transcript(utterances: [Utterance(start: 0, end: 1, text: "a", original: "b", other: "c", voice: 2)], complete: true)
        transcript.topics = [Topic(start: 0, title: "光")]
        let read = try JSONDecoder().decode(Transcript.self, from: try JSONEncoder().encode(transcript))
        #expect(read == transcript)
        // 前の版のファイルも読める
        let old = try JSONDecoder().decode(Transcript.self, from: Data(#"{"utterances":[{"id":"00000000-0000-0000-0000-000000000000","start":0,"end":1,"speaker":"teacher","text":"a"}],"complete":true}"#.utf8))
        #expect(old.topics == nil && old.utterances.first?.voice == nil)
    }
}
