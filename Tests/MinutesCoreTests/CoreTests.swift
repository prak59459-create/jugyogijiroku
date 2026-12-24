import Foundation
import Testing
@testable import MinutesCore

@Suite struct DayTests {
    @Test func readsAndWritesDates() throws {
        #expect(day("2027-04-12").label == "4月12日（月）")
        #expect(day("2027-04-12").description == "2027-04-12")
        #expect(day("2027-12-31").adding(1) == day("2028-01-01"))
        #expect(day("2027-04-12").days(until: day("2027-05-01")) == 19)
        for text in ["2027-02-30", "2027-02-29", "2100-02-29", "2027-04-31", "2027-13-01", "2027-00-10", "2027-05-00", "2027-4-1", "二〇二七-04-12"] { #expect(Day(text) == nil, "\(text)") }
        for text in ["2028-02-29", "2000-02-29", "2027-12-31", "2027-01-01", "2027-06-30"] { #expect(Day(text).map { Day($0.date) }?.description == text, "\(text)") }
    }

    @Test func acceptsImpossibleDatesFromServer() throws {
        let days = try JSONDecoder().decode([Day].self, from: Data(#"["2027-02-30"]"#.utf8))
        #expect(days == [day("2027-03-02")])
    }

    @Test func formatsClock() {
        #expect(Clock.text(3930.9) == "65:30")
        #expect(Clock.seconds("65:30") == 3930)
        #expect(Clock.seconds("1:75") == nil)
    }
}

@Suite struct DateAnnotatorTests {
    /// 2027-04-12 は月曜
    private func annotate(_ text: String) -> String {
        DateAnnotator.annotate(text, on: day("2027-04-12"), nextLesson: day("2027-04-15"))
    }

    @Test func addsDatesToSchedules() {
        #expect(annotate("来週の月曜日に集めます。") == "来週の月曜日（2027-04-19）に集めます。")
        #expect(annotate("今週の金曜までに提出。") == "今週の金曜（2027-04-16）までに提出。")
        #expect(annotate("再来週の水曜日にテストです。") == "再来週の水曜日（2027-04-28）にテストです。")
        #expect(annotate("金曜日までの宿題です。") == "金曜日（2027-04-16）までの宿題です。")
        #expect(annotate("明日までに出してください。") == "明日（2027-04-13）までに出してください。")
        #expect(annotate("5月6日までに提出。") == "5月6日（2027-05-06）までに提出。")
        #expect(annotate("２０日までに提出。") == "２０日（2027-04-20）までに提出。")
        #expect(annotate("20日に小テストをします。") == "20日（2027-04-20）に小テストをします。")
        for text in ["3日に1回、ノートを提出。", "8日に集めたノートを返します。提出は不要です。", "8日にやったテストを返します。"] {
            #expect(annotate(text) == text)
        }
        #expect(annotate("次回までにワークをやること。") == "次回（2027-04-15）までにワークをやること。")
    }

    @Test func readsNextYear() {
        let text = DateAnnotator.annotate("1月10日までに提出。", on: day("2027-12-20"))
        #expect(text == "1月10日（2028-01-10）までに提出。")
    }

    @Test func leavesHistoryAlone() {
        #expect(annotate("1945年8月15日に戦争が終わりました。") == "1945年8月15日に戦争が終わりました。")
        #expect(annotate("1868年1月3日のことはテストに出します。") == "1868年1月3日のことはテストに出します。")
    }
}

@Suite struct TimetableTests {
    private var timetable: Timetable {
        var timetable = Timetable()
        timetable[2, 1] = "国語"
        timetable[2, 2] = "理科"
        timetable[5, 3] = "理科"
        return timetable
    }

    @Test func findsLessons() {
        #expect(timetable.slots(on: day("2027-04-12")).map(\.subject) == ["国語", "理科"])
        #expect(timetable.slots(on: day("2027-04-13")).isEmpty)
        #expect(timetable.nextDay(of: "理科", after: day("2027-04-12")) == day("2027-04-15"))
        #expect(timetable.nextDay(of: "国語", after: day("2027-04-12")) == day("2027-04-19"))
        #expect(timetable.nextDay(of: "音楽", after: day("2027-04-12")) == nil)
    }

    @Test func findsCurrentPeriod() throws {
        func at(_ hour: Int, _ minute: Int) throws -> Int? {
            timetable.period(at: try #require(Day.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day("2027-04-12").date)))?.number
        }
        #expect(try at(8, 30) == nil)
        #expect(try at(8, 45) == 1)
        #expect(try at(9, 39) == 1)
        #expect(try at(9, 41) == 2)
        #expect(try at(15, 30) == nil)
    }

    /// 2027-04-12 は、1時間目 (8:50–9:40) が国語、2時間目 (9:50–10:40) が理科
    @Test func guessesLessonOfRecording() throws {
        func guess(_ hour: Int, _ minute: Int, minutes: Double) throws -> (String, Int)? {
            let date = try #require(Day.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day("2027-04-12").date))
            return timetable.guess(recordedAt: date, seconds: minutes * 60).map { ($0.slot.subject, Timetable.minutes(of: $0.start)) }
        }
        // 日時が録り始めの時
        let first = try #require(try guess(8, 48, minutes: 55))
        #expect(first.0 == "国語" && first.1 == 8 * 60 + 48)
        // 日時が録り終わりの時
        let second = try #require(try guess(10, 42, minutes: 52))
        #expect(second.0 == "理科" && second.1 == 9 * 60 + 50)
        #expect(try guess(16, 0, minutes: 30) == nil)
    }

    @Test func survivesJSON() throws {
        let data = try JSONEncoder().encode(timetable)
        #expect(try JSONDecoder().decode(Timetable.self, from: data) == timetable)
    }

    @Test func putsSubjectHeadingsInOrder() {
        #expect(SubjectTemplate.headings(for: "理科", in: SubjectTemplate.standard) == [
            "要点", "授業の流れ", "重要語句", "実験・観察", "公式・法則", "質疑応答", "宿題", "テスト範囲", "次回", "AIの補足",
        ])
    }
}

@Suite struct GlossaryTests {
    @Test func correctsLongWordsFirst() {
        let glossary = Glossary(entries: [
            GlossaryEntry(word: "屈折", misheard: ["靴説", ""]),
            GlossaryEntry(word: "屈折角", misheard: ["靴説書く"], subject: "理科"),
        ])
        #expect(glossary.correct("靴説書くは靴説の角度", subject: "理科") == "屈折角は屈折の角度")
        #expect(glossary.correct("靴説書く", subject: "国語") == "屈折書く")
        #expect(glossary.words(for: "国語") == ["屈折"])
    }

    /// 漢字で書かれた聞き間違いは、読みではない
    @Test func findsReadings() {
        let glossary = Glossary(entries: [GlossaryEntry(word: "屈折", misheard: ["靴説", "くっせつ", "クッセツ", ""]), GlossaryEntry(word: "CEP", misheard: ["C E P"])])
        #expect(glossary.hints(for: "理科") == [.init(written: "屈折", readings: ["くっせつ", "クッセツ"]), .init(written: "CEP", readings: ["C E P"])])
    }
}

@Suite struct KanjiNumberTests {
    @Test(arguments: [
        ("十二月二十五日までに、五十二ページをやってきてください", "12月25日までに、52ページをやってきてください"),
        ("ワークの二十四ページから二十六ページ、来週の月曜日", "ワークの24ページから26ページ、来週の月曜日"),
        ("教科書二十四から二十六ページ", "教科書24から26ページ"),
        ("七月一日、三年一組、九時一分", "7月1日、3年1組、9時1分"),
        ("九時十分に始めて、五十分授業、十分休み、二十分で", "9時10分に始めて、50分授業、10分休み、20分で"),
        ("一七六七年、千七百八十九年、二〇二六年、明治四十三年", "1767年、1789年、2026年、明治43年"),
        ("7月一日、3年一組、3分の二", "7月1日、3年1組、3分の2"),
        ("三分の二と十分の一", "3分の2と10分の1"),
        ("一万五千円、三億五千万円、七万人", "1万5000円、3億5000万円、7万人"),
        ("宿題は三番と四番と、三、四、五問目", "宿題は3番と4番と、3、4、5問目"),
        ("第一章の一時間目、二時間、三世紀", "第1章の1時間目、2時間、3世紀"),
        ("約四十人、三十度、幅百フィート、千年前", "約40人、30度、幅100フィート、1000年前"),
        ("四年間で五度目", "4年間で5度目"),
        ("唯一、三番だけが残る", "唯一、3番だけが残る"),
        ("一月十日、一月ほど", "1月10日、一月ほど"),
    ])
    func readsCounts(text: String, expected: String) { #expect(KanjiNumber.arabic(in: text) == expected) }

    @Test(arguments: [
        "三角形と四角形、二酸化炭素、一次関数、二次方程式、三平方の定理", "一番大事。一度に。一つ、二人。十分に。一時的に。一部。一日中",
        "二、三日で終わる。二三日。二、三ページ。数十人、十数人、何百年", "三日月、三日坊主、第二日曜日、第二月曜日、第二次世界大戦、第一人者",
        "百年戦争、三十年戦争、二月革命、八月十八日の政変、三・一独立運動", "五分五分、十人十色、百人一首、三位一体、一日一善、三日三晩",
        "五月雨、二月堂、千葉、千歳空港、八百屋、万葉集、十字架、赤十字、従三位", "二万五千分の一の地形図、三点一四、二十四節気、十七条の憲法", "",
        "一二三四五六七八九十、九九九九九九九九九九九九九九九九九九九九九九番",
    ])
    func keepsWords(text: String) { #expect(KanjiNumber.arabic(in: text) == text) }

    @Test func keepsGlossary() {
        #expect(KanjiNumber.arabic(in: "十一番関数と十一番", except: ["十一番関数", ""]) == "十一番関数と11番")
    }

    /// 漢数字で書かれた期限も、宿題の期限として読める
    @Test func findsDeadline() {
        let text = KanjiNumber.arabic(in: "ワークの二十四ページは、四月十九日までに提出してください。")
        #expect(DateAnnotator.annotate(text, on: day("2027-04-12")) == "ワークの24ページは、4月19日（2027-04-19）までに提出してください。")
    }
}

@Suite struct NameBookTests {
    @Test func hidesAndRestoresNames() {
        var names = NameBook()
        names.detect(in: "田中さんと佐々木先生、林くん。連絡は a.b@example.com か 03-1234-5678 まで。皆さん、生徒さん、理科先生。")
        #expect(names.entries.map(\.text) == ["田中", "佐々木", "林", "a.b@example.com", "03-1234-5678"])
        let text = "田中さんと林くんが森林について発表。"
        let masked = names.mask(text)
        #expect(masked == "［名前1］さんと［名前3］くんが森林について発表。")
        #expect(names.unmask(masked) == text)
        #expect(names.unmask("[名前１]さん、［名前99］さん") == "田中さん、［名前99］さん")
    }

    @Test func keepsNumbersAfterRemoval() {
        var names = NameBook()
        names.add("田中")
        names.add("鈴木")
        names.remove(1)
        names.detect(in: "田中さん")
        #expect(names.mask("田中さんと鈴木さん") == "田中さんと［名前2］さん")
        #expect(names.unmask("［名前1］さん") == "田中さん")
        names.add("高橋")
        #expect(names.mask("高橋さん") == "［名前3］さん")
    }
}

@Suite struct SearchTests {
    private let minutes = Minutes(date: day("2027-04-12"), period: 2, subject: "理科", title: "光の性質", body: "## 要点\n\n- 光ファイバーは全反射を使う\n- ＡＢＣ")

    @Test func ignoresWidthAndCase() {
        #expect(Search.find(Search.terms("abc 光"), in: minutes) != nil)
        #expect(Search.find(Search.terms("ふぁいばー"), in: minutes) == nil)
        #expect(Search.find(Search.terms("全反射　理科"), in: minutes)?.snippet == "光ファイバーは全反射を使う")
        #expect(Search.find([], in: minutes) == nil)
    }

    @Test func showsPlainText() {
        let history = Minutes(
            date: day("2027-05-13"), period: 1, subject: "社会", title: "奈良時代", body: "## 要点\n\n- **743年**に墾田永年私財法が出た。 [28:40]\n\n## 人物・年号\n\n- 聖武天皇")
        #expect(Search.find(["743"], in: history)?.snippet == "743年に墾田永年私財法が出た。")
        #expect(Search.find(["人物"], in: history)?.snippet == "人物・年号")
        #expect(Search.find(["奈良"], in: history)?.snippet == "743年に墾田永年私財法が出た。")
    }

    @Test func findsTimeInTranscript() {
        let transcript = Transcript(utterances: [
            Utterance(start: 1, end: 2, text: "始めます"), Utterance(start: 65, end: 70, text: "これが全反射です"),
        ])
        #expect(Search.find(["全反射"], in: transcript)?.time == 65)
        #expect(Search.find(["全反射", "屈折"], in: transcript) == nil)
    }

    /// ファイルを読み解かずに除く時も、見つかるものは変わらない
    @Test func findsInFiles() throws {
        let folder = try TemporaryFolder()
        let texts = ["二次関数のグラフ", "2次関数の「頂点」と、ＤＮＡ", "先生は\"覚えて\"と言った。1/2 と a\\b", "", "teacher", "It starts at the end."]
        let files = try texts.enumerated().map { index, text -> (id: String, url: URL) in
            let url = folder.url.appending(path: "\(index).json")
            try JSONFile.write(Transcript(utterances: [Utterance(start: 3, end: 5, text: text)], complete: true), to: url)
            return (id: "\(index)", url: url)
        }
        func ids(_ query: String) -> [String] { Search.find(Search.terms(query), inFiles: files).keys.sorted() }
        #expect(ids("関数") == ["0", "1"] && ids("2次関数") == ["1"] && ids("dna") == ["1"] && ids("関数 頂点") == ["1"])
        #expect(ids("\"覚えて\"") == ["2"] && ids("1/2") == ["2"] && ids("a\\b") == ["2"] && ids("グラフ") == ["0"] && ids("荘園").isEmpty)
        // ファイルの項目の名前や、話した人の印は、話した言葉ではない
        #expect(ids("teacher") == ["4"] && ids("START") == ["5"] && ids("end") == ["5"] && ids("speaker").isEmpty && ids("text").isEmpty)
        #expect(Search.find(["関数"], inFiles: files + [(id: "none", url: folder.url.appending(path: "none.json"))]).count == 2)
    }

    /// 言葉のありそうな発言だけを読み解いても、全部を読み解いた時と同じ所を見つける
    @Test func findsTheSamePlaceInFiles() throws {
        let folder = try TemporaryFolder(), url = folder.url.appending(path: "transcript.json")
        let texts = ["始めます", "中かっこは {", "}\" と \"} と {\"text\":\"光\"} を書く", "円記号 \\", "\\\"光\\", "光の屈折と\n反射", "屈折率", "ＡＢＣ と abc", "最後"]
        var utterances = texts.enumerated().map { Utterance(start: Double($0) * 10, end: Double($0) * 10 + 5, speaker: $0 % 2 == 0 ? .teacher : .student, text: $1) }
        utterances[0].original = "屈折を始めます"
        utterances[1].full = "えー、反射の中かっこは {"
        utterances[2].doubts = ["{", "光", "書く"]
        utterances[5].original = "光の反射 {"
        let transcript = Transcript(utterances: utterances, complete: true, topics: [Topic(start: 0, title: "屈折率")])
        for encoder in [JSONEncoder(), JSONEncoder()].enumerated() {
            if encoder.offset == 1 { encoder.element.outputFormatting = [.sortedKeys, .prettyPrinted] }
            try encoder.element.encode(transcript).write(to: url)
            for query in ["屈折", "光", "反射", "屈折率 光", "光 屈折率", "中かっこ", "{", "}", "\\", "\"", "abc", "ａｂｃ 最後", "書く", "えー", "text", "ない 光", "始めます 最後"] {
                let terms = Search.terms(query)
                #expect(Search.find(terms, inFiles: [(id: "a", url: url)])["a"] == Search.find(terms, in: transcript), "「\(query)」")
            }
        }
        #expect(Search.find(["屈折"], inFiles: [(id: "a", url: url)])["a"]?.time == 50)
    }
}

@Suite struct MarkdownFileTests {
    @Test func survivesRoundTrip() throws {
        let minutes = Minutes(
            id: "abc-123", date: day("2027-04-12"), period: nil, subject: "情報・専門", title: "\"引用\": と --- と\\n", body: "## 要点\n\n---\n- a: b",
            conflictOf: "old")
        #expect(MarkdownFile.minutes(from: MarkdownFile.text(for: minutes)) == minutes)
    }

    @Test func namesFilesSafely() {
        let minutes = Minutes(id: "0123456789", date: day("2027-04-12"), period: 2, subject: "理/科:?", title: "", body: "")
        #expect(MarkdownFile.name(for: minutes) == "2027-04-12_2限_理・科・・_01234567.md")
    }

    @Test func rejectsOtherFiles() {
        #expect(MarkdownFile.minutes(from: "# ただのメモ") == nil)
        #expect(MarkdownFile.minutes(from: "---\nid: a\n---\n本文") == nil)
    }
}

@Suite struct NoteLineTests {
    @Test func separatesTimesAndMarks() {
        var line = NoteLine("- 光の直進 [02:40][65:30]")
        #expect(line.kind == .bullet && line.text == "光の直進" && line.times == [160, 3930])
        line = NoteLine("  - A: はい [09:28]")
        #expect(line.indent == 1 && line.text == "A: はい")
        line = NoteLine("- 発表 [20:10]-[20:18]")
        #expect(line.text == "発表" && line.times == [1210, 1218])
        #expect(NoteLine("- 発表 [20:10-20:18]").times == [1210])
        line = NoteLine("- 作者は太宰治。【00:00】【01:10】")
        #expect(line.text == "作者は太宰治。" && line.times == [0, 70])
        line = NoteLine("- 反射の法則【[07:15]】【[09:28]】")
        #expect(line.text == "反射の法則" && line.times == [435, 568])
        line = NoteLine("- already：もう（[11:20]、[12:25]）")
        #expect(line.text == "already：もう" && line.times == [680, 745])
        #expect(NoteLine("- [ ] ワーク").kind == .check(false))
        #expect(NoteLine("- [x] ワーク").kind == .check(true))
        #expect(NoteLine("2. まとめ").kind == .number("2"))
        #expect(NoteLine("### 補足").kind == .heading)
        #expect(NoteLine("3.14 は円周率").kind == .text)
        #expect(NoteLine("・宿題").text == "宿題")
    }
}
