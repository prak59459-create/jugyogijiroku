import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import MinutesCore

/// 続いた日数、よく出た言葉、授業新聞、学期のふりかえり
@Suite struct RecordsTests {
    /// 月曜と火曜と木曜に授業がある
    private var timetable: Timetable {
        var timetable = Timetable()
        timetable.subjects = [2: [1: "理科"], 3: [1: "数学"], 5: [1: "国語"]]
        return timetable
    }

    @Test func countsStreaks() {
        let recorded: Set<Day> = [day("2027-04-12"), day("2027-04-13"), day("2027-04-15"), day("2027-04-19")]
        // 水曜と週末は授業がないので、途切れない
        #expect(Records.streak(recorded, timetable: timetable, until: day("2027-04-19")) == .init(current: 4, longest: 4))
        // 今日の分はまだ録っていなくてもよい
        #expect(Records.streak(recorded, timetable: timetable, until: day("2027-04-20")).current == 4)
        // 火曜に録らなかった
        #expect(Records.streak(recorded, timetable: timetable, until: day("2027-04-21")) == .init(current: 0, longest: 4))
        #expect(Records.streak([], timetable: timetable, until: day("2027-04-21")) == .init())
        #expect(Records.hasClass(on: day("2027-04-14"), Timetable()) && !Records.hasClass(on: day("2027-04-18"), Timetable()))
    }

    @Test func ranksWords() {
        let texts = ["光合成は葉緑体で行う。先生が教科書の光合成の図を見せた。", "葉緑体の中で光合成。50分の授業。50分。"]
        #expect(Records.words(in: texts).map(\.text) == ["光合成", "葉緑体"])
        #expect(Records.words(in: texts).first?.count == 3)
        let lines = ["はい、では始めます。", "はい、これは大事なわけですね。", "はい、光が曲がるわけですね。", "ここが境目なわけですね。"]
        let utterances = lines.enumerated().map { Utterance(start: Double($0.offset), end: Double($0.offset) + 1, text: $0.element) }
        let habits = Records.habits(in: utterances)
        #expect(habits.count == 2 && habits.contains(.init(text: "はい、", count: 3)) && habits.contains(.init(text: "…わけですね", count: 3)))
        // 生徒の話し方は数えない
        #expect(Records.habits(in: utterances.map { Utterance(start: $0.start, end: $0.end, speaker: .student, text: $0.text) }).isEmpty)
    }

    private let minutes = [
        Minutes(id: "a", date: day("2027-04-12"), period: 2, subject: "理科", title: "光の屈折", body: "## 要点\n\n- 光は屈折する [02:10]\n- **屈折角**は入射角より小さい\n\n## テスト範囲\n\n- 中間テスト（2027-05-10）: 光"),
        Minutes(id: "b", date: day("2027-04-14"), period: 1, subject: "数学", title: "一次関数", body: "## 要点\n\n- 傾きと切片"),
        Minutes(id: "c", date: day("2027-04-05"), period: 1, subject: "理科", title: "光の直進", body: "## 要点\n\n- 光はまっすぐ進む"),
    ]

    @Test func writesNewspaper() throws {
        let homework = [
            Homework(id: "h", minutesId: "a", subject: "理科", text: "ワーク", due: day("2027-04-16")),
            Homework(id: "old", minutesId: "c", subject: "理科", text: "プリント", due: day("2027-04-09")),
        ]
        let lessons = [Lesson(id: "a", date: day("2027-04-12"), subject: "理科", startedAt: day("2027-04-12").date, duration: 3000)]
        let paper = try #require(Newspaper.make(week: day("2027-04-15"), minutes: minutes, lessons: lessons, homework: homework))
        #expect(paper.monday == day("2027-04-12") && paper.number == 2 && paper.lessonCount == 2 && paper.seconds == 3000)
        #expect(paper.articles.map(\.subject) == ["理科", "数学"] && paper.articles[0].headline == "光の屈折")
        #expect(paper.articles[0].points == ["光は屈折する", "屈折角は入射角より小さい"])
        #expect(paper.homework == ["4月16日（金）まで 理科 ワーク"] && paper.exams.count == 1)
        #expect(Newspaper.make(week: day("2027-05-01"), minutes: minutes, lessons: [], homework: []) == nil)
        #expect(Newspaper.weeks(minutes) == [day("2027-04-12"), day("2027-04-05")])
    }

    @Test func reviewsTerm() {
        let term = SchoolTerm(containing: day("2027-04-12"))
        #expect(term.start == day("2027-04-01") && term.end == day("2027-07-31") && term.label == "2027年度 1学期")
        #expect(SchoolTerm(containing: day("2027-12-31")).end == day("2027-12-31") && SchoolTerm(containing: day("2027-02-03")).label == "2026年度 3学期")
        let lessons = [Lesson(id: "a", date: day("2027-04-12"), subject: "理科", startedAt: day("2027-04-12").date, duration: 3000)]
        var card = Card(id: "k", minutesId: "a", subject: "理科", front: "屈折", back: "光が曲がること")
        card.interval = 8
        let homework = [Homework(id: "h", minutesId: "a", subject: "理科", text: "ワーク", due: day("2027-04-16"), done: true)]
        let review = TermReview.make(term, minutes: minutes, lessons: lessons, cards: [card], homework: homework, timetable: timetable, today: day("2027-04-20"))
        #expect(review.lessonCount == 3 && review.days == 1 && review.streak == 1 && review.learned == 1 && review.homeworkDone == 1)
        #expect(review.subjects.map(\.name) == ["理科", "数学"] && review.subjects[0].lessons == 2)
        #expect(TermReview.terms([day("2027-04-12"), day("2027-05-01"), day("2027-02-01")]).map(\.number) == [1, 3])
    }

    // MARK: 送る前の確かめ、ふりがな、手書き

    @Test func findsForgottenNames() {
        let text = "佐藤が答えた。次は佐藤さん、［名前1］、田中角栄の話。山田は休み。"
        #expect(NameHunter.leftovers(in: text) == [.init(name: "佐藤", count: 2), .init(name: "山田", count: 1)])
        #expect(NameHunter.leftovers(in: text, ignoring: ["山田"]).map(\.name) == ["佐藤"])
        #expect(NameHunter.ranges(of: ["佐藤"], in: text).map { String(text[$0]) } == ["佐藤", "佐藤"])
    }

    @Test func readsHardKanji() {
        #expect(Furigana.isHard(Character("齟")) && !Furigana.isHard(Character("光")) && !Furigana.isHard(Character("あ")))
        let text = "二人の間に齟齬がある。"
        // 読めた時は、難しい漢字のある言葉に、ひらがなの読みが付く
        for item in Furigana.items(in: text) {
            #expect(text[item.range].contains("齟") || text[item.range].contains("齬"))
            #expect(item.reading.allSatisfy { Letters.isHiragana($0) })
        }
        #expect(Furigana.items(in: "光の反射").isEmpty)
        #expect(Reading.hiragana(latin: "shōnen") == "しょうねん" && Reading.hiragana(latin: "kōgōsei") == "こうごうせい")
    }

    @Test func picksHandwriting() {
        #expect(HandwritingReader.unit(of: "薔薔薔") == "薔" && HandwritingReader.unit(of: "光合 光合 光合") == "光合")
        #expect(HandwritingReader.unit(of: "薔薇薔") == "薔" && HandwritingReader.unit(of: "光合成") == nil && HandwritingReader.unit(of: "") == nil)
        #expect(HandwritingReader.withLookalikes(["力", "刀"]) == ["力", "カ", "刀"])
    }

    /// 印刷した字と同じ形の字なら、読めない漢字も候補に出る
    @Test func readsDrawnKanji() async throws {
        for word in ["薔", "光", "齟齬"] {
            let found = await HandwritingReader.candidates(in: try drawing(of: word), isShort: true)
            #expect(found.contains(word), "\(word): \(found)")
        }
    }

    /// 白い紙に黒で書いた字
    private func drawing(of text: String) throws -> CGImage {
        let font = CTFontCreateWithName("HiraMaruProN-W4" as CFString, 120, nil)
        let string = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(string), width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let context = try #require(CGContext(
            data: nil, width: Int(width) + 40, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.textPosition = CGPoint(x: 20, y: 36)
        CTLineDraw(line, context)
        return try #require(context.makeImage())
    }
}

/// 1 日 1 回の控え
@Suite struct SnapshotTests {
    private let folder: TemporaryFolder
    private let source: BackupSource
    private var snapshots: Snapshots { Snapshots(source: source) }

    init() throws {
        folder = try TemporaryFolder()
        source = BackupSource(documents: folder.url.appending(path: "Documents"), data: folder.url.appending(path: "Data"))
        for path in ["議事録", "録音/理科", "データ"] { try FileManager.default.createDirectory(at: source.url(path), withIntermediateDirectories: true) }
        try write("議事録/a.md", MarkdownFile.text(for: minutes))
        try write("録音/理科/lesson.json", "{}")
        try write("録音/理科/transcript.json", "[1]")
        try write("録音/理科/audio.m4a", "sound")
        try write("録音/理科/audio.caf", "large sound")
        try JSONFile.write(["h": Homework(id: "h", subject: "理科", text: "ワーク")], to: source.url("データ/homework.json"))
    }

    private var minutes: Minutes { Minutes(id: "a", date: day("2027-04-12"), period: 1, subject: "理科", title: "光", body: "本文") }

    private func write(_ path: String, _ text: String) throws { try Data(text.utf8).write(to: source.url(path)) }
    private func read(_ path: String) throws -> String { try String(contentsOf: source.url(path), encoding: .utf8) }

    @Test func takesAndCompares() throws {
        try snapshots.take("2027-04-12")
        #expect(snapshots.names() == ["2027-04-12"])
        #expect(snapshots.minutes(in: "2027-04-12") == [minutes])
        // 圧縮する前の録音は控えない
        #expect(!BackupSource.exists(snapshots.url("録音/理科/audio.caf", in: "2027-04-12")))
        let homework = ["h": Homework(id: "h", subject: "理科", text: "ワーク")]
        let same = snapshots.difference(in: "2027-04-12", minutes: ["a": minutes], homework: homework, study: StudyData(), folders: ["理科"])
        #expect(same.isEmpty)

        var changed = minutes
        changed.body = "書き直した本文"
        try write("録音/理科/transcript.json", "[2]")
        let found = snapshots.difference(in: "2027-04-12", minutes: ["a": changed], homework: [:], study: StudyData(), folders: ["理科"])
        #expect(found.minutes.map(\.isGone) == [false] && found.transcripts == ["理科"] && found.lessons.isEmpty && found.homework == 1)
        let gone = snapshots.difference(in: "2027-04-12", minutes: [:], homework: homework, study: StudyData(), folders: [])
        #expect(gone.minutes.map(\.isGone) == [true] && gone.lessons == ["理科"])
    }

    @Test func bringsBackLessons() throws {
        try snapshots.take("2027-04-12")
        try write("録音/理科/transcript.json", "[2]")
        try write("録音/理科/audio.m4a", "cut sound")
        try snapshots.bringBack(lesson: "理科", in: "2027-04-12")
        // 今ある音声には触らない
        #expect(try read("録音/理科/transcript.json") == "[1]" && read("録音/理科/audio.m4a") == "cut sound")
        try FileManager.default.removeItem(at: source.url("録音/理科"))
        try snapshots.bringBack(lesson: "理科", in: "2027-04-12")
        #expect(try read("録音/理科/audio.m4a") == "sound")
        // 控えは、戻した後も残る
        #expect(BackupSource.exists(snapshots.url("録音/理科/audio.m4a", in: "2027-04-12")))
    }

    @Test func dropsOldSnapshots() throws {
        for name in ["2027-04-01", "2027-04-12", "2027-04-12 0930"] { try snapshots.take(name) }
        snapshots.clean(on: day("2027-04-16"))
        #expect(snapshots.names() == ["2027-04-12 0930", "2027-04-12"])
        #expect(Snapshots.label("2027-04-12") == "4月12日（月）" && Snapshots.label("2027-04-12 0930") == "4月12日（月） 09:30 元に戻す前")
    }
}
