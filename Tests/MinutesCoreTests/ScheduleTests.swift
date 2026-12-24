import Foundation
import Testing
@testable import MinutesCore

/// 祝日、締切の知らせ、カレンダー、持ち物、テストの日、時間割の読み取り
@Suite struct ScheduleTests {
    @Test func knowsHolidays() {
        #expect(Holidays.name(of: day("2027-01-01")) == "元日")
        #expect(Holidays.name(of: day("2027-01-11")) == "成人の日")
        // 2027 年の春分の日は日曜なので、次の月曜が振替休日
        #expect(Holidays.name(of: day("2027-03-21")) == "春分の日" && Holidays.name(of: day("2027-03-22")) == "振替休日")
        #expect(Holidays.name(of: day("2027-07-19")) == "海の日" && Holidays.name(of: day("2027-09-23")) == "秋分の日")
        // 2026 年は、敬老の日と秋分の日にはさまれた日が休み
        #expect(Holidays.name(of: day("2026-09-22")) == "国民の休日")
        // 2027 年の憲法記念日は月曜。5 月 6 日は休みではない。
        #expect(Holidays.name(of: day("2027-05-06")) == nil)
        // 2026 年の憲法記念日は日曜なので、5 月 6 日が振替休日
        #expect(Holidays.name(of: day("2026-05-06")) == "振替休日")
        #expect(Holidays.name(of: day("2027-04-12")) == nil)
    }

    @Test func usesSpecialDaysAndWeeks() {
        let monday = day("2027-04-12")
        var timetable = Timetable()
        timetable[monday.weekday, 1] = "国語"
        #expect(timetable.slots(on: monday).map(\.subject) == ["国語"])
        // 祝日は授業を出さない。出すこともできる。
        #expect(timetable.slots(on: day("2027-07-19")).isEmpty && timetable.holiday(on: day("2027-07-19")) == "海の日")
        timetable.keepsHolidays = true
        #expect(timetable.slots(on: day("2027-07-19")).count == 1)
        timetable.vacations = [.init(name: "夏休み", start: day("2027-07-20"), end: day("2027-08-31"))]
        #expect(timetable.slots(on: day("2027-07-26")).isEmpty && timetable.holiday(on: day("2027-07-26")) == "夏休み")
        // B 週
        timetable.setSubject("数学", weekday: monday.weekday, period: 1, isWeekB: true)
        timetable.anchor = monday
        #expect(timetable.slots(on: monday).map(\.subject) == ["国語"] && timetable.slots(on: day("2027-04-19")).map(\.subject) == ["数学"])
        #expect(timetable.isWeekB(day("2027-04-05")) && !timetable.isWeekB(day("2027-04-26")))
        // 短縮授業
        let short = [Timetable.Period(number: 1, start: 530, end: 570)]
        timetable.specials = [.init(day: monday, note: "短縮", periods: short)]
        #expect(timetable.slots(on: monday).first?.period.end == 570 && timetable.end(of: 1, on: monday).map { Timetable.minutes(of: $0) } == 570)
        timetable.specials = [.init(day: monday, note: "遠足", periods: [])]
        #expect(timetable.slots(on: monday).isEmpty && timetable.holiday(on: monday) == "遠足")
        // 先生と教室
        timetable.specials = nil
        timetable.details = [Timetable.key(monday.weekday, 1): .init(teacher: "田中先生", room: "理科室")]
        #expect(timetable.slots(on: monday).first?.room == "理科室")
    }

    @Test func plansDeadlineAlarms() throws {
        let now = try #require(Day.calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day("2027-04-12").date))
        let homework = [
            Homework(id: "a", subject: "理科", text: "レポート", due: day("2027-04-13")),
            Homework(id: "b", subject: "数学", text: "ワーク", due: day("2027-04-12")),
            Homework(id: "c", subject: "英語", text: "単語", due: day("2027-04-20"), done: true),
            Homework(id: "d", subject: "国語", text: "作文"),
        ]
        let alarms = DeadlineAlarms.plan(homework, now: now)
        // 今日の朝の分は、もう過ぎている
        #expect(alarms.map(\.id) == ["hw-a-evening", "hw-a-morning"])
        #expect(alarms.first?.title == "理科の宿題は明日まで" && alarms.first.map { Timetable.minutes(of: $0.date) } == 19 * 60)
    }

    @Test func writesCalendarFile() {
        let text = CalendarFile.text([.init(id: "a", day: day("2027-04-13"), title: "理科の宿題: レポート, 図も", note: String(repeating: "長い説明", count: 20))], stamp: Date(timeIntervalSince1970: 0))
        #expect(text.hasPrefix("BEGIN:VCALENDAR\r\n") && text.hasSuffix("END:VCALENDAR\r\n"))
        #expect(text.contains("DTSTART;VALUE=DATE:20270413\r\n") && text.contains("DTEND;VALUE=DATE:20270414\r\n"))
        #expect(text.contains("SUMMARY:理科の宿題: レポート\\, 図も"))
        #expect(text.contains("DTSTAMP:19700101T000000Z"))
        // 1 行は 75 バイトまで
        #expect(text.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
    }

    @Test func findsBelongingsAndExams() {
        var timetable = Timetable()
        let tuesday = day("2027-04-13")
        timetable[tuesday.weekday, 2] = "理科"
        let minutes = [
            Minutes(id: "s1", date: day("2027-04-06"), period: 2, subject: "理科", title: "前", body: "## 次回\n\n- 定規を持ってくる。"),
            Minutes(id: "s2", date: day("2027-04-12"), period: 2, subject: "理科", title: "光", body: "## 次回\n\n- 凸レンズ。**分度器**を持ってくる。[47:00]\n- 復習\n\n## テスト範囲\n\n- 中間テスト（2027-05-10）: 98ページから149ページ\n- 期末（2027-03-01）"),
        ]
        let items = Belongings.items(on: tuesday, timetable: timetable, minutes: minutes)
        #expect(items.count == 1 && items.first?.text == "凸レンズ。分度器を持ってくる。")
        let exams = ExamDates.upcoming(minutes, from: day("2027-04-12"))
        #expect(exams.map(\.day) == [day("2027-05-10")] && exams.first?.subject == "理科")
    }

    @Test func readsTimetablePhoto() {
        let pieces: [TimetableReader.Piece] = [
            .init(text: "月", x: 0.3, y: 0.1), .init(text: "火", x: 0.5, y: 0.1), .init(text: "水曜", x: 0.7, y: 0.1),
            .init(text: "1", x: 0.1, y: 0.3), .init(text: "２", x: 0.1, y: 0.5),
            .init(text: "国語", x: 0.31, y: 0.31), .init(text: "数字", x: 0.5, y: 0.3), .init(text: "英語", x: 0.69, y: 0.52),
            .init(text: "情報処理", x: 0.3, y: 0.49), .init(text: "時間割", x: 0.5, y: 0.02),
        ]
        let table = TimetableReader.read(pieces, subjects: ["国語", "数学", "英語"])
        #expect(table[2]?[1] == "国語" && table[3]?[1] == "数学" && table[4]?[2] == "英語" && table[2]?[2] == "情報処理")
        #expect(table.values.flatMap(\.values).allSatisfy { $0 != "時間割" })
        #expect(TimetableReader.read([.init(text: "国語", x: 0.5, y: 0.5)], subjects: []).isEmpty)
    }
}
