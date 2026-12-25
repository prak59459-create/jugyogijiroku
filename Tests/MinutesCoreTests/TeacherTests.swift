import Foundation
import Testing
@testable import MinutesCore
@testable import MinutesEngine

/// 声で見分けた人と、先生ごとに覚える声と言葉
@Suite struct TeacherTests {
    /// 2 人の声の代わりにする、向きの違う短い声紋
    private let first: [Float] = [1, 0, 0], second: [Float] = [0, 1, 0]

    private func person(_ print: [Float], _ seconds: Double) -> LessonVoices.Person {
        LessonVoices.Person(VoiceGroups.Voice(print: VoiceGroups.unit(print), seconds: seconds))
    }

    private func isNear(_ print: [Float]?, _ other: [Float]) -> Bool { VoiceGroups.similarity(print ?? [], other) > 0.999 }

    private func lesson(_ id: String, _ date: String, subject: String = "理科", period: Int? = 2) -> Lesson {
        Lesson(id: id, date: day(date), period: period, subject: subject, startedAt: Date(timeIntervalSince1970: 0))
    }

    // MARK: 授業の中の人

    @Test func marksSpeakers() {
        var transcript = Transcript(utterances: (0..<5).map { Utterance(start: Double($0), end: Double($0) + 1, text: "\($0)") }, complete: true)
        transcript.mark([.teacher, .student(1), nil, .student(nil), .student(2)], keepsSpeakers: false)
        #expect(transcript.utterances.map(\.speaker) == [.teacher, .student, .teacher, .student, .student])
        #expect(transcript.utterances.map(\.voice) == [0, 1, nil, nil, 2])
        transcript.swap(1, 0)
        #expect(transcript.utterances.map(\.speaker) == [.student, .teacher, .teacher, .student, .student])
        #expect(transcript.utterances.map(\.voice) == [1, 0, nil, nil, 2])
        transcript.give(2, to: 1)
        #expect(transcript.utterances.map(\.voice) == [1, 0, nil, nil, 1])
        // 録音中に自分で切り替えた授業では、話した人は変えない
        transcript.mark([.student(1), .teacher, .student(1), .teacher, .student(2)], keepsSpeakers: true)
        #expect(transcript.utterances.map(\.speaker) == [.student, .teacher, .teacher, .student, .student])
        #expect(transcript.utterances.map(\.voice) == [1, 0, nil, nil, 2])
    }

    @Test func joinsPeople() throws {
        let heard = [VoiceGroups.Voice(print: first, seconds: 8), .init(print: second, seconds: 16), .init(print: second, seconds: 48)]
        var voices = LessonVoices(heard)
        let copy = try JSONDecoder().decode(LessonVoices.self, from: JSONEncoder().encode(voices))
        #expect(copy == voices && copy.people[2]?.voice == heard[2])
        voices.give(2, to: 1)
        #expect(voices.people.count == 2 && voices.people[1] == person(second, 64))
        voices.swap(0, 1)
        #expect(voices.people[0] == person(second, 64) && voices.people[1] == person(first, 8))
        // 声を覚えていない人と入れ替えても、なくならない
        voices.swap(1, 3)
        #expect(voices.people[1] == nil && voices.people[3] == person(first, 8))
        voices.give(3, to: 1)
        #expect(voices.people[1] == person(first, 8) && voices.people[3] == nil)
        let before = voices
        voices.give(5, to: 0)
        #expect(voices == before)
    }

    // MARK: 先生の名前

    @Test func findsTeacher() {
        var timetable = Timetable()
        // 2027-04-12 は月曜（2）
        let slots: [(weekday: Int, period: Int, subject: String, teacher: String)] = [
            (2, 2, "理科", "佐藤先生"), (4, 1, "理科", "鈴木先生"), (3, 1, "国語", "田中先生"), (3, 2, "英語", ""),
        ]
        var details: [String: Timetable.Detail] = [:]
        for slot in slots {
            timetable.setSubject(slot.subject, weekday: slot.weekday, period: slot.period, isWeekB: false)
            details[Timetable.key(slot.weekday, slot.period)] = Timetable.Detail(teacher: slot.teacher)
        }
        timetable.details = details
        let monday = day("2027-04-12")
        #expect(timetable.teacher(of: "理科", on: monday, period: 2) == "佐藤先生")
        // 先生が 2 人いる科目は、時間割にない時限だと分からない
        #expect(timetable.teacher(of: "理科", on: monday, period: 5) == nil)
        // 1 人だけなら、時限が変わっても、その先生
        #expect(timetable.teacher(of: "国語", on: monday, period: 2) == "田中先生")
        #expect(timetable.teacher(of: "国語", on: monday, period: nil) == "田中先生")
        #expect(timetable.teacher(of: "英語", on: monday, period: nil) == nil)
        #expect(TeacherBook.names(for: lesson("a", "2027-04-12"), in: timetable) == ["佐藤先生", "理科"])
        #expect(TeacherBook.names(for: lesson("a", "2027-04-12", period: 5), in: timetable) == ["理科"])
    }

    // MARK: 声

    @Test func learnsVoice() throws {
        var book = TeacherBook()
        let timetable = Timetable()
        func learn(_ lesson: Lesson, teacher: [Float], _ seconds: Double, student: Double = 0) {
            var voices = LessonVoices([VoiceGroups.Voice(print: VoiceGroups.unit(teacher), seconds: seconds)])
            if student > 0 { voices.people[1] = person([0, 0, 1], student) }
            book.learn(lesson, Transcript(), voices, timetable: timetable)
        }
        // 先生があまり話していない授業では覚えない
        learn(lesson("short", "2027-04-01"), teacher: first, 30)
        learn(lesson("talk", "2027-04-02"), teacher: first, 100, student: 200)
        #expect(book.teachers.isEmpty)
        learn(lesson("1", "2027-04-05"), teacher: [1, 0.2, 0], 600, student: 100)
        learn(lesson("2", "2027-04-06"), teacher: [1, 0, 0.3], 900)
        // 代わりの先生の授業があっても、いつもの先生の声のまま
        learn(lesson("3", "2027-04-07"), teacher: second, 2000)
        let voice = try #require(book.voice(for: lesson("4", "2027-04-08"), in: timetable))
        #expect(VoiceGroups.similarity(voice, first) > 0.95 && VoiceGroups.similarity(voice, second) < 0.2)
        #expect(book.voice(for: lesson("5", "2027-04-08", subject: "国語"), in: timetable) == nil)

        // 科目を直した授業は、前の科目には残さない
        learn(lesson("3", "2027-04-07", subject: "国語"), teacher: second, 2000)
        #expect(book.teachers["理科"]?.map(\.lesson) == ["1", "2"] && isNear(book.voice(of: "国語"), second))
        book.forget(lesson: "3")
        #expect(book.teachers["国語"] == nil)

        // 新しい授業だけを使う
        for number in 0..<TeacherBook.kept { learn(lesson("n\(number)", day("2027-05-01").adding(number).description), teacher: second, 600) }
        #expect(book.teachers["理科"]?.count == TeacherBook.kept && isNear(book.voice(of: "理科"), second))
        // 前の授業を処理し直しても、並びは日付の順のまま
        learn(lesson("n5", "2027-05-06"), teacher: second, 700)
        let names = (0..<TeacherBook.kept).map { "n\($0)" }
        #expect(book.teachers["理科"]?.map(\.lesson) == names)
        let copy = try JSONDecoder().decode(TeacherBook.self, from: JSONEncoder().encode(book))
        #expect(copy == book)
        book.forget(teacher: "理科")
        #expect(book == TeacherBook())
    }

    /// 聞き直す時に使う声紋は、同じ人の授業の分だけを合わせる
    @Test func remembersFocus() throws {
        var book = TeacherBook()
        let timetable = Timetable()
        func learn(_ id: String, _ voice: [Float], focus: [Float]?) {
            let voices = LessonVoices([VoiceGroups.Voice(print: VoiceGroups.unit(voice), seconds: 600)])
            book.learn(lesson(id, "2027-04-0\(id)"), Transcript(), voices, focus: focus, timetable: timetable)
        }
        let next = lesson("9", "2027-04-09")
        learn("1", first, focus: nil)
        #expect(book.focus(for: next, in: timetable) == nil && book.voice(for: next, in: timetable) != nil)
        learn("2", first, focus: [1, 0])
        learn("3", first, focus: [0, 1])
        learn("4", second, focus: [-1, 0])
        let focus = try #require(book.focus(for: next, in: timetable))
        #expect(isNear(focus, VoiceGroups.unit([1, 1])))
        // 見分け直しただけなら残し、先生が別の人に変わったら消す
        learn("2", first, focus: nil)
        #expect(book.focus(for: next, in: timetable) == focus)
        learn("2", second, focus: nil)
        #expect(isNear(book.focus(for: next, in: timetable), [-1, 0]))
        // 先生があまり話していない授業では覚えない
        book.learn(next, Transcript(), LessonVoices([.init(print: first, seconds: 10)]), focus: [1, 0], timetable: timetable)
        #expect(book.teachers["理科"]?.map(\.lesson) == ["1", "2", "3", "4"])
        let old = try JSONDecoder().decode(TeacherBook.Part.self, from: Data(#"{"lesson":"a","date":"2027-04-01","words":["光"]}"#.utf8))
        #expect(old.focus == nil && old.words == ["光"])
    }

    // MARK: 言葉

    @Test func findsWordsInLesson() {
        let lines = [
            Utterance(start: 0, end: 5, text: "光合成は葉緑体で行われます。光合成に使うのは二酸化炭素です。"),
            Utterance(start: 5, end: 9, text: "葉緑体の問題です。問題を見て。2027と2027。"),
            Utterance(start: 9, end: 12, speaker: .student, text: "気孔ですか。気孔ですね。"),
            Utterance(start: 12, end: 15, text: "蒸散と蒸散。", doubts: ["蒸散"]),
            Utterance(start: 15, end: 18, text: "給食と給食。", aside: true),
        ]
        #expect(TeacherBook.words(in: lines) == ["光合成", "葉緑体"])
    }

    @Test func picksWordsOfTeacher() {
        var book = TeacherBook()
        let lessons: [(id: String, teacher: String, words: [String])] = [
            ("a1", "佐藤先生", ["光合成", "葉緑体", "予想"]), ("a2", "佐藤先生", ["光合成", "葉緑体", "予想"]), ("a3", "佐藤先生", ["光合成", "観察"]),
            ("b1", "鈴木先生", ["葉緑体", "予想"]), ("c1", "田中先生", ["予想"]),
        ]
        for item in lessons { book.learn(.init(lesson: item.id, date: day("2027-04-12"), words: item.words), of: item.teacher) }
        // 1 回だけの言葉と、何人もの先生が使う言葉は除く。その先生だけの言葉が先。
        #expect(book.words(of: "佐藤先生") == ["光合成", "葉緑体"])
        #expect(book.words(of: "鈴木先生").isEmpty && book.words(of: "知らない先生").isEmpty)
        var timetable = Timetable()
        timetable.setSubject("理科", weekday: 2, period: 2, isWeekB: false)
        timetable.details = [Timetable.key(2, 2): .init(teacher: "佐藤先生")]
        #expect(book.words(for: lesson("d", "2027-04-12"), in: timetable) == ["光合成", "葉緑体"])

        // 辞書の言葉は、覚えた言葉より先に渡し、同じ言葉は 2 回渡さない
        let glossary = Glossary(entries: [GlossaryEntry(word: "葉緑体")])
        #expect(glossary.hints(for: "理科", learned: ["光合成", "葉緑体"]).map(\.written) == ["葉緑体", "光合成"])
    }

    @Test func leavesOutTooManyWords() {
        var book = TeacherBook()
        let words = (0..<100).map { "用語\($0)" }
        for id in ["a", "b"] { book.learn(.init(lesson: id, date: day("2027-04-12"), words: words), of: "佐藤先生") }
        #expect(book.words(of: "佐藤先生").count == TeacherBook.hints)
    }
}

/// もう 1 度聞く所を決める
@Suite struct AgainTests {
    private func piece(_ start: Double, _ end: Double, _ text: String = "あ") -> SpeechEngine.Piece {
        SpeechEngine.Piece(text: text, start: start, end: end, isFinal: true)
    }

    private func isNear(_ found: [Range<Double>], _ expected: [Range<Double>]) -> Bool {
        found.count == expected.count && zip(found, expected).allSatisfy { abs($0.lowerBound - $1.lowerBound) < 0.001 && abs($0.upperBound - $1.upperBound) < 0.001 }
    }

    @Test func findsParts() {
        let pieces = [piece(0.2, 4), piece(5, 9), piece(9.4, 10), piece(10.2, 14), piece(15, 15.4), piece(16, 20), piece(32, 36), piece(36.2, 37)]
        let speakers: [VoiceGroups.Speaker?] = [.teacher, .teacher, .student(1), .teacher, nil, .teacher, .teacher, nil]
        // となりの人との境目は間の真ん中。長い間で分ける。声が分からない発言は、前後が先生なら先生のもの。
        let found = VoiceTeller.parts(of: speakers, in: pieces)
        #expect(isNear(found.map(\.span), [0..<9.2, 9.2..<10.1, 10.1..<20.5, 31.5..<36.1, 36.1..<37.5]), "\(found)")
        #expect(found.map(\.isFollowed) == [true, false, true, true, false])
        #expect(isNear(VoiceTeller.samples(of: speakers, in: pieces), [0..<4, 4.8..<9, 10..<14, 15.8..<20, 31.8..<36]))
        // 話す人を見分けていなければ、長い間だけで分ける
        let whole = VoiceTeller.parts(of: nil, in: pieces)
        #expect(isNear(whole.map(\.span), [0..<20.5, 31.5..<37.5]) && whole.allSatisfy { !$0.isFollowed })
        #expect(VoiceTeller.parts(of: [], in: []).isEmpty && VoiceTeller.parts(of: nil, in: []).isEmpty)
        #expect(isNear(VoiceTeller.parts(of: [.teacher], in: [piece(1, 5)]).map(\.span), [0.5..<5.5]))
    }

    @Test func carriesSpeakers() {
        let old = [piece(0, 4), piece(5, 9), piece(9.5, 10), piece(12, 20)]
        let speakers: [VoiceGroups.Speaker?] = [.teacher, .student(1), nil, .student(2)]
        // 分け方が変わっても、いちばん長く重なる発言から引き継ぐ。重ならなければ、近いほう。
        let new = [piece(0, 2), piece(2.1, 5.5), piece(6, 9.8), piece(9.6, 9.9), piece(10.2, 11), piece(11.5, 11.9), piece(12, 13), piece(13, 25), piece(30, 31)]
        #expect(VoiceTeller.carry(speakers, from: old, to: new) == [
            .teacher, .teacher, .student(1), nil, nil, .student(2), .student(2), .student(2), .student(2),
        ])
        #expect(VoiceTeller.carry([], from: [], to: [piece(0, 1)]) == [nil] && VoiceTeller.carry(speakers, from: old, to: old) == speakers)
    }

    @Test func listensAroundLines() {
        // 前後に少し足すが、となりの発言には入らない
        let found = VoiceTeller.spans(of: [0.1...2, 2.1...3, 5...6])
        #expect(found.map(\.lowerBound) == [0, 2, 4.8] && found.map(\.upperBound) == [2.1, 3.2, 6.2])
    }
}
