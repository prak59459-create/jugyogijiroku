import Foundation
import Testing
@testable import MinutesCore

@MainActor @Suite struct LibraryTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    private func open() throws -> Library {
        try Library(documents: folder.url.appending(path: "Documents"), data: folder.url.appending(path: "Data"))
    }

    private func file(_ path: String) -> URL { folder.url.appending(path: path) }

    @Test func keepsEverythingAcrossLaunches() throws {
        var library = try open()
        let minutes = Minutes(id: "m1", date: day("2027-04-12"), period: 2, subject: "理科", title: "光", body: "## 要点\n\n- A\n\n## 宿題\n\n- [ ] ワーク（期限: 2027-04-19）")
        try library.save(minutes, byAI: true)
        try library.updateNames { $0.add("田中") }

        library = try open()
        #expect(library.minutes == ["m1": minutes])
        let homework = try #require(library.homework.values.first)
        #expect(homework.text == "ワーク" && homework.due == day("2027-04-19") && homework.minutesId == "m1" && homework.id == library.homework.keys.first)
        #expect(library.names.entries.map(\.text) == ["田中"])
        #expect(library.dirtyItems.map(\.id) == ["m1", homework.id])
        #expect(library.aiLines("m1") == ["## 要点", "- A", "## 宿題", "- [ ] ワーク（期限: 2027-04-19）"])
        #expect(library.unreadable.isEmpty)
    }

    @Test func renamesFileWithItsContent() throws {
        let library = try open()
        var minutes = Minutes(id: "m1", date: day("2027-04-12"), period: 2, subject: "理科", title: "", body: "本文")
        try library.save(minutes)
        minutes.subject = "数学"
        try library.save(minutes)
        let files = try FileManager.default.contentsOfDirectory(atPath: file("Documents/Minutes").path)
        #expect(files == ["2027-04-12_2限_数学_m1.md"])
    }

    @Test func survivesBrokenFiles() throws {
        var library = try open()
        try library.save(Minutes(id: "m1", date: day("2027-04-12"), subject: "理科", title: "", body: "- [ ] A"))
        try library.save(Homework(id: "h1", subject: "理科", text: "ワーク"))
        try Data("{".utf8).write(to: file("Data/homework.json"))
        try Data("{".utf8).write(to: file("Data/sync.json"))
        try Data("ただのメモ".utf8).write(to: file("Documents/Minutes/memo.md"))

        library = try open()
        #expect(library.minutes.count == 1 && library.homework.isEmpty)
        #expect(Set(library.unreadable) == ["homework.json", "sync.json", "memo.md"])
        // 記録が消えた議事録は送り直す
        #expect(library.dirtyItems.map(\.id) == ["m1"])
        // 壊れたファイルも残っている
        let left = try FileManager.default.contentsOfDirectory(atPath: file("Data").path).filter { $0.hasSuffix(".broken") }
        #expect(left.count == 2)
    }

    @Test func forgetsUnsentAndTellsSentDeletes() throws {
        let library = try open()
        try library.save(Minutes(id: "m1", date: day("2027-04-12"), subject: "", title: "", body: ""))
        try library.save(Minutes(id: "m2", date: day("2027-04-12"), subject: "", title: "", body: ""))
        try library.updateSync { $0[.minutes, "m2"] = SyncMeta(version: 3) }
        try library.delete(.minutes, id: "m1")
        try library.delete(.minutes, id: "m2")
        #expect(library.minutes.isEmpty)
        #expect(library.sync.minutes == ["m2": SyncMeta(version: 3, dirty: true, deleted: true)])
    }

    @Test func remembersOwnWriting() throws {
        let library = try open()
        try library.save(Minutes(id: "m1", date: day("2027-04-12"), subject: "", title: "", body: "- AI の文"), byAI: true)
        var minutes = try #require(library.minutes["m1"])
        minutes.body = MinutesText.settingMemo("自分の文", in: "- AI の文\n- 足した文")
        try library.save(minutes)
        #expect(library.aiLines("m1") == ["- AI の文"])
        // 外の AI が書き足した行だけが増える
        minutes.body += "\n\n## まとめ\n\n- 外の AI の文"
        try library.apply(minutes)
        #expect(library.aiLines("m1") == ["- AI の文", "## まとめ", "- 外の AI の文"])
    }
}

@MainActor @Suite struct LessonStoreTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    @Test func keepsLessonsAcrossLaunches() throws {
        var store = try LessonStore(documents: folder.url)
        let lesson = Lesson(id: "l1", date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date(timeIntervalSince1970: 1_800_000_000), marks: [Mark(1.5)])
        try store.save(lesson)
        try store.save(Transcript(utterances: [Utterance(start: 0, end: 1, text: "はい")], complete: true), for: "l1")
        try store.update("l1") { $0.subject = "数学" }

        store = try LessonStore(documents: folder.url)
        #expect(store.lessons["l1"]?.subject == "数学" && store.lessons["l1"]?.marks == [Mark(1.5)])
        #expect(store.transcript("l1")?.utterances.first?.text == "はい")
        #expect(store.audioURL("l1") == nil)

        // AI が考えたことも残り、考えずに書き直すと消える
        #expect(store.thinking("l1") == nil)
        try store.save(thinking: "1. 宿題", for: "l1")
        #expect(try LessonStore(documents: folder.url).thinking("l1") == "1. 宿題")
        try store.save(thinking: "", for: "l1")
        #expect(store.thinking("l1") == nil)
        try store.delete("l1")
        #expect(try LessonStore(documents: folder.url).lessons.isEmpty)
    }

    @Test func findsAudioWithoutLessonFile() throws {
        let store = try LessonStore(documents: folder.url)
        try store.save(Lesson(id: "l1", date: day("2027-04-12"), subject: "理科", startedAt: Date()))
        let audio = try #require(store.recordingURL("l1"))
        try Data([1]).write(to: audio)
        try Data("{".utf8).write(to: audio.deletingLastPathComponent().appending(path: "lesson.json"))
        let lesson = try #require(LessonStore(documents: folder.url).lessons.values.first)
        #expect(lesson.stage == .recording && lesson.subject == "不明")
    }
}
