import Foundation
import Testing
@testable import MinutesCore

@Suite struct DayTests {
    @Test func readsAndWritesDates() throws {
        #expect(day("2027-04-12").label == "4月12日（月）")
        #expect(day("2027-04-12").description == "2027-04-12")
        #expect(day("2027-12-31").adding(1) == day("2028-01-01"))
        #expect(day("2027-04-12").days(until: day("2027-05-01")) == 19)
        #expect(Day("2027-02-30") == nil)
        #expect(Day("2027-4-1") == nil)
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
