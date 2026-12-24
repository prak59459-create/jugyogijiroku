import AVFoundation
import Foundation
import Testing
@testable import MinutesCore

/// 録音の聞こえ方、印、時刻のずれ、授業の時間、時間割の時刻
@Suite struct RecordingTests {
    /// 1 秒を 4 つに分けた音の大きさ。声のある秒は、4 つのうち 3 つが声。
    private func levels(seconds: Int, floor: Float, voice: Float, voiced: (Int) -> Bool) -> [Float] {
        (0..<seconds).flatMap { second -> [Float] in
            voiced(second) ? [voice, floor, voice, voice] : [floor, floor + 1, floor, floor - 1]
        }
    }

    @Test func tellsHowWellVoiceIsHeard() {
        let clear = VoiceMeter.measure(levels(seconds: 40, floor: -60, voice: -30) { $0 % 3 != 0 }, length: 0.25)
        #expect(clear.hearing == .clear)
        #expect(clear.difference == 30)
        // 最後に声がしたのは 38 秒目
        #expect(clear.lastVoice == 39)
        #expect(clear.spoken == 26)

        let faint = VoiceMeter.measure(levels(seconds: 40, floor: -60, voice: -50) { $0 % 3 != 0 }, length: 0.25)
        #expect(faint.hearing == .faint)
        let quiet = VoiceMeter.measure(levels(seconds: 40, floor: -60, voice: -30) { _ in false }, length: 0.25)
        #expect(quiet.hearing == .quiet && quiet.lastVoice == nil)
        let silent = VoiceMeter.measure(levels(seconds: 40, floor: -100, voice: -100) { _ in false }, length: 0.25)
        #expect(silent.hearing == .silent)
        // 初めは、まだ分からない
        let early = VoiceMeter.measure(levels(seconds: 10, floor: -100, voice: -100) { _ in false }, length: 0.25)
        #expect(early.hearing == .unknown)

        #expect(VoiceMeter.Hearing.faint.warning(isEarly: false) != nil)
        #expect(VoiceMeter.Hearing.silent.warning(isEarly: false) != nil)
        // 自習の時などは、声がしなくても知らせない
        #expect(VoiceMeter.Hearing.quiet.warning(isEarly: false) == nil)
        #expect(VoiceMeter.Hearing.quiet.warning(isEarly: true) != nil)
        #expect(VoiceMeter.Hearing.clear.warning(isEarly: true) == nil)

        var again = clear
        again.restart()
        #expect(again.hearing == .unknown && again.spoken == 26)
    }

    @Test func restsOnlyWhenClassSeemsOver() {
        // 声がよく聞こえていない時は休まない
        #expect(!EarlyEnd.isOver(time: 3000, lastVoice: nil, spoken: 0, remaining: 100))
        #expect(!EarlyEnd.isOver(time: 3000, lastVoice: 100, spoken: 30, remaining: 100))
        // 時間割の終わりが近く、5 分声がしない
        #expect(EarlyEnd.isOver(time: 2700, lastVoice: 2400, spoken: 900, remaining: 600))
        #expect(!EarlyEnd.isOver(time: 2699, lastVoice: 2400, spoken: 900, remaining: 600))
        // まだ授業の途中
        #expect(!EarlyEnd.isOver(time: 2700, lastVoice: 2000, spoken: 900, remaining: 1200))
        // 時間割にない録音は、10 分声がしない時
        #expect(EarlyEnd.isOver(time: 2600, lastVoice: 2000, spoken: 900, remaining: nil))
        #expect(!EarlyEnd.isOver(time: 2599, lastVoice: 2000, spoken: 900, remaining: nil))
    }

    @Test func scoresPlacement() {
        #expect(PlacementScore.points(3) == 0)
        #expect(PlacementScore.points(12) == 45)
        #expect(PlacementScore.points(40) == 100)
        #expect(PlacementScore.points(14) > PlacementScore.points(13))
        #expect(PlacementScore.match(PlacementScore.sentence) == 1)
        // 数字の書き方と句読点の違いは見ない
        #expect(PlacementScore.match("今日は光の反射と屈折について勉強します 教科書の142ページを開いてください") == 1)
        #expect(PlacementScore.match("") == 0)

        // 声と雑音の差が 30dB
        let levels: [Float] = (0..<120).map { $0 % 4 == 0 ? -60 : -30 }
        let read = PlacementScore(place: "机の上", levels: levels, length: 0.085, heard: PlacementScore.sentence)
        #expect(read.difference == 30 && read.reading == 1)
        #expect(read.points == Int((PlacementScore.points(30) * 0.4 + 60).rounded()))
        // 決めた文を読まなかった時は、音の大きさだけで決める
        let unread = PlacementScore(place: "机の中", levels: levels, length: 0.085, heard: "全く関係のない話をしています")
        #expect(unread.reading == nil && unread.points == Int(PlacementScore.points(30).rounded()))
        #expect(!unread.advice.isEmpty)
    }

    @Test func readsOldAndNewMarks() throws {
        let json = #"[1.5, {"time": 3, "kind": "exam"}, {"time": 4, "kind": "later"}]"#
        let marks = try JSONDecoder().decode([Mark].self, from: Data(json.utf8))
        #expect(marks == [Mark(1.5), Mark(3, .exam), Mark(4)])
        let written = try JSONEncoder().encode([Mark(1.5), Mark(3, .exam)])
        // 種類のない印は、前の版でも読めるように、時刻だけを書く
        #expect(String(decoding: written, as: UTF8.self).hasPrefix("[1.5,{"))
        #expect(try JSONDecoder().decode([Mark].self, from: written) == [Mark(1.5), Mark(3, .exam)])
        #expect(Set(Mark.Kind.allCases.map(\.label)).count == Mark.Kind.allCases.count)
    }

    @Test func shiftsTimesWhenTrimmed() {
        let shift = TimeShift(start: 10, end: 100)
        #expect(shift.moved(5) == nil && shift.moved(50) == 40 && shift.moved(101) == nil)

        var lesson = Lesson(
            date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date(timeIntervalSince1970: 1_800_000_000), duration: 120,
            marks: [Mark(5), Mark(50, .exam)], speakerChanges: [.init(time: 5, speaker: .student), .init(time: 50, speaker: .teacher)])
        lesson.endedAt = lesson.startedAt.addingTimeInterval(120)
        let trimmed = shift.applied(to: lesson)
        #expect(trimmed.marks == [Mark(40, .exam)])
        // 切り取った所で生徒に切り替えていたので、始めから生徒になる
        #expect(trimmed.speakerChanges == [.init(time: 0, speaker: .student), .init(time: 40, speaker: .teacher)])
        #expect(trimmed.duration == 90)
        #expect(trimmed.startedAt == lesson.startedAt.addingTimeInterval(10))
        #expect(trimmed.endedAt == trimmed.startedAt.addingTimeInterval(90))

        let transcript = Transcript(utterances: [
            Utterance(start: 0, end: 8, text: "前"), Utterance(start: 8, end: 12, text: "またぐ"), Utterance(start: 50, end: 60, text: "中"),
            Utterance(start: 99, end: 110, text: "後ろにまたぐ"), Utterance(start: 100, end: 110, text: "後"),
        ])
        let kept = shift.applied(to: transcript).utterances
        #expect(kept.map(\.text) == ["またぐ", "中", "後ろにまたぐ"])
        #expect(kept.map(\.start) == [0, 40, 89] && kept.map(\.end) == [2, 50, 90])

        // 切り取った所の時刻は消す
        let longer = TimeShift(start: 10, end: 300)
        #expect(longer.applied(to: "- 光は直進する。[02:40][00:05]") == "- 光は直進する。[02:30]")
        #expect(longer.applied(to: "- 範囲 [01:00-01:30]") == "- 範囲 [00:50-01:20]")
        #expect(shift.applied(to: "- 後ろ [02:40]") == "- 後ろ ")
        // 前に足した時は、後ろへずれる
        #expect(TimeShift(start: -30).applied(to: "- 宿題 [00:10]") == "- 宿題 [00:40]")
    }

    @Test func findsClassTime() {
        let lines: [(Double, String)] = [
            (10, "昨日のテレビ見た？"), (40, "見てない"), (100, "起立、礼、着席"), (110, "今日は光の反射です。"), (1500, "反射の法則は大事です。"),
            (2950, "宿題はワークです。"), (3000, "これで今日の授業を終わります。"), (3050, "あ、レポートは明日までに提出です。"), (3300, "部活行こう"), (3400, "うん"),
        ]
        let utterances = lines.map { Utterance(start: $0.0, end: $0.0 + 8, text: $0.1) }
        let scheduled = 120.0...3120.0
        // 終わりのあいさつの後の、提出の話までが授業
        #expect(ClassTime.range(in: utterances, length: 3500, scheduled: scheduled) == 100...3058)

        // 印を付けた所は残す
        let marked = ClassTime.mark(utterances, length: 3500, scheduled: scheduled, marks: [3305])
        #expect(marked.filter { $0.aside == true }.map(\.text) == ["昨日のテレビ見た？", "見てない", "うん"])
        // 時間割と全く合わない時は、何もしない
        let shifted = ClassTime.mark(utterances, length: 3500, scheduled: 5000...8000, marks: [])
        #expect(shifted.allSatisfy { $0.aside == nil })
        #expect(Transcript(utterances: marked).spoken.count == 7)
    }

    /// 2027-04-12 は、1時間目 (8:50–9:40) が国語、2時間目 (9:50–10:40) が理科
    @Test func findsClassesByTime() throws {
        let monday = day("2027-04-12")
        var timetable = Timetable()
        timetable[monday.weekday, 1] = "国語"
        timetable[monday.weekday, 2] = "理科"
        func at(_ hour: Int, _ minute: Int) throws -> Date {
            try #require(Day.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: monday.date))
        }
        let range = try #require(timetable.range(of: 2, on: monday))
        let start = try at(9, 50), end = try at(10, 40), firstEnd = try at(9, 40)
        #expect(range == start...end)
        #expect(timetable.end(of: 1, on: monday) == firstEnd)

        let before = try at(8, 49), late = try at(8, 59), over = try at(9, 0), morning = try at(8, 0), early = try at(7, 0)
        #expect(timetable.starting(at: before)?.subject == "国語")
        #expect(timetable.starting(at: late)?.subject == "国語")
        #expect(timetable.starting(at: over) == nil)
        #expect(timetable.next(from: morning, within: 60)?.subject == "国語")
        #expect(timetable.next(from: early, within: 60) == nil)

        // 休み時間に録り終えた短い録音は、どの授業か確かではない
        let breakTime = try at(9, 44)
        let unsure = try #require(timetable.guess(recordedAt: breakTime, seconds: 360))
        #expect(unsure.slot.subject == "国語" && !unsure.isSure)
        let sure = try #require(timetable.guess(recordedAt: start, seconds: 3000))
        #expect(sure.slot.subject == "理科" && sure.isSure)
    }

    @Test func cleansVoiceWithoutChangingLength() {
        let cleaner = VoiceCleaner()
        var noise = Noise(seed: 3)
        let input = (0..<48_000).map { index -> Float in
            let time = Double(index) / VoiceCleaner.rate
            let voice = index > 16_000 ? Float(sin(2 * .pi * 180 * time) * 0.2) : 0
            return voice + noise.next() * 0.01
        }
        var output: [Float] = []
        for start in stride(from: 0, to: input.count, by: 1_000) { output += cleaner.process(Array(input[start..<min(start + 1_000, input.count)])) }
        // 16 ミリ秒（256 個）遅れる分を除いて、同じ長さ
        #expect(output.count >= input.count - 512 && output.count <= input.count)
        #expect(output.allSatisfy { $0.isFinite && abs($0) <= 0.98 })

        let silence = VoiceCleaner().process([Float](repeating: 0, count: 8_000))
        #expect(silence.allSatisfy { abs($0) < 1e-4 })
    }
}

/// 試験で使う、決まった並びの雑音
struct Noise {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 2_654_435_761 &+ 1 }

    /// -1 から 1
    mutating func next() -> Float {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Float(Double(state >> 11) / Double(1 << 53)) * 2 - 1
    }

    mutating func uniform() -> Double { Double(next() + 1) / 2 }
}

/// 2 台で録った録音を合わせる。切り取り。「取り込み」のフォルダ。
@Suite struct RecordingMergeTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    private func url(_ name: String) -> URL { folder.url.appending(path: name) }

    /// 話し声のように、声のある所とない所が不規則に続く音。高い音も入れる。
    private func speech(seconds: Double, seed: UInt64) -> [Float] {
        var random = Noise(seed: seed)
        let count = Int(seconds * 16_000)
        var samples = [Float](repeating: 0, count: count), index = 0, isVoice = false
        while index < count {
            let length = Int((isVoice ? 0.2 + random.uniform() * 1.2 : 0.1 + random.uniform() * 0.8) * 16_000)
            if isVoice {
                let pitch = 120 + random.uniform() * 100
                for offset in 0..<min(length, count - index) {
                    let time = Double(offset) / 16_000, envelope = Float(sin(Double.pi * Double(offset) / Double(length)))
                    samples[index + offset] = (Float(sin(2 * .pi * pitch * time)) * 0.5 + random.next() * 0.5) * envelope
                }
            }
            index += length
            isVoice.toggle()
        }
        return samples
    }

    /// voice の first から count 個に、gain を掛け、雑音を足す
    private func recording(_ voice: [Float], from first: Int, count: Int, gain: Float, seed: UInt64) -> [Int16] {
        var noise = Noise(seed: seed)
        return (0..<count).map { index -> Int16 in
            let value = voice[first + index] * gain + noise.next() * 0.01
            return Int16(max(-1, min(1, value)) * 32_000)
        }
    }

    private func write(_ samples: [Int16], to url: URL) throws {
        let file = try RecordingFile(url: url)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: RecordingFile.format, frameCapacity: AVAudioFrameCount(samples.count)))
        buffer.frameLength = AVAudioFrameCount(samples.count)
        let data = try #require(buffer.int16ChannelData?[0])
        samples.withUnsafeBufferPointer { data.update(from: $0.baseAddress!, count: samples.count) }
        try file.append(buffer)
        try file.finish()
    }

    /// 相手は 3.2 秒あとに録り始め、60 秒録った
    @Test(arguments: [false, true]) func mergesTwoRecordings(otherIsClearer: Bool) throws {
        let voice = speech(seconds: 64, seed: 7), second = 16_000
        let mine = recording(voice, from: 0, count: 60 * second, gain: otherIsClearer ? 0.1 : 0.6, seed: 1)
        let theirs = recording(voice, from: Int(3.2 * Double(second)), count: 60 * second, gain: otherIsClearer ? 0.6 : 0.1, seed: 2)

        let alignment = try #require(RecordingMerger.align(RecordingMerger.levels(mine), RecordingMerger.levels(theirs)))
        #expect(abs(alignment.offset - 3.2) < 0.02, "\(alignment)")
        #expect(alignment.drift == 0)

        try write(mine, to: url("mine.caf"))
        try write(theirs, to: url("theirs.caf"))
        let result = try RecordingMerger.merge(url("mine.caf"), url("theirs.caf"), into: url("merged.caf"))
        #expect(result.start == 0)
        // 自分の録音が終わった後は、相手の録音しかない
        #expect(otherIsClearer ? result.share > 0.85 : result.share < 0.15, "\(result)")
        let merged = try AVAudioFile(forReading: url("merged.caf"))
        let seconds = Double(merged.length) / merged.processingFormat.sampleRate
        #expect(seconds >= 63.2 && seconds <= 63.7)
    }

    @Test func refusesDifferentLessons() {
        let mine = recording(speech(seconds: 60, seed: 11), from: 0, count: 60 * 16_000, gain: 0.5, seed: 1)
        let theirs = recording(speech(seconds: 60, seed: 12), from: 0, count: 60 * 16_000, gain: 0.5, seed: 2)
        #expect(RecordingMerger.align(RecordingMerger.levels(mine), RecordingMerger.levels(theirs)) == nil)
        // 短すぎる録音は合わせない
        #expect(RecordingMerger.align(RecordingMerger.levels(Array(mine.prefix(5 * 16_000))), RecordingMerger.levels(theirs)) == nil)
    }

    @Test func trimsRecording() async throws {
        try write(recording(speech(seconds: 10, seed: 3), from: 0, count: 10 * 16_000, gain: 0.5, seed: 1), to: url("a.caf"))
        try AudioEncoder.encode(url("a.caf"), to: url("a.m4a"))
        try await AudioTrimmer.trim(url("a.m4a"), to: 2...7, into: url("b.m4a"))
        let file = try AVAudioFile(forReading: url("b.m4a"))
        #expect(abs(Double(file.length) / file.processingFormat.sampleRate - 5) < 0.2)
        // 元の録音はそのまま
        #expect(abs(Double(try AVAudioFile(forReading: url("a.m4a")).length) / 16_000 - 10) < 0.2)
    }

    @Test func listsAndClearsInbox() throws {
        let inbox = Inbox(folder: folder.url), place = url(Inbox.name)
        #expect(try inbox.list().isEmpty)
        for (name, size) in [("授業.m4a", 100), ("動画.MOV", 50), ("重ね録り.qta", 10), ("メモ.txt", 10), ("空.m4a", 0)] {
            try Data(repeating: 1, count: size).write(to: place.appending(path: name))
        }
        let items = try inbox.list()
        #expect(items.map(\.name) == ["動画.MOV", "授業.m4a", "重ね録り.qta"])
        #expect(Inbox.isRecording("a.wav") && !Inbox.isRecording("a.pdf") && !Inbox.isRecording("a"))

        let first = try #require(items.first)
        try inbox.clear(first)
        #expect(try inbox.list().map(\.name) == ["授業.m4a", "重ね録り.qta"])
        let bin = url(BackupFolder.trash)
        let moved = try FileManager.default.subpathsOfDirectory(atPath: bin.path).filter { $0.hasSuffix("動画.MOV") }
        #expect(moved.count == 1)
        // 同じ名前でも、大きさか日時が違えば別のもの
        #expect(first.key != Inbox.Item(name: first.name, size: first.size + 1, modified: first.modified).key)
    }
}

/// 録音を置き換えた時の、授業のファイルと議事録
@MainActor @Suite struct AudioEditingStoreTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    @Test func replacesAudioAndRewritesTimes() throws {
        let store = try LessonStore(documents: folder.url)
        try store.save(Lesson(id: "l1", date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        let caf = try #require(store.recordingURL("l1")), new = folder.url.appending(path: "new.m4a")
        try Data([1]).write(to: caf)
        try Data([2, 3]).write(to: new)
        try store.replaceAudio("l1", with: new)
        #expect(store.audioURL("l1") == store.encodedURL("l1"))
        #expect(!FileManager.default.fileExists(atPath: caf.path) && !FileManager.default.fileExists(atPath: new.path))
        #expect(try Data(contentsOf: #require(store.encodedURL("l1"))) == Data([2, 3]))

        let library = try Library(documents: folder.url.appending(path: "Documents"), data: folder.url.appending(path: "Data"))
        let body = "## 要点\n\n- 光は直進する。[02:40]\n- 切った所 [00:05]"
        try library.save(Minutes(id: "l1", date: day("2027-04-12"), period: 2, subject: "理科", title: "光", body: body), byAI: true)
        try library.rewrite("l1") { TimeShift(start: 10).applied(to: $0) }
        #expect(library.minutes["l1"]?.body == "## 要点\n\n- 光は直進する。[02:30]\n- 切った所 ")
        // AI が書いた行のままになる
        #expect(library.aiLines("l1")?.contains("- 光は直進する。[02:30]") == true)
    }
}
