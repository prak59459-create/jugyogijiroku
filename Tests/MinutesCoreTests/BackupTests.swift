import Foundation
import Testing
@testable import MinutesCore

@Suite struct BackupFolderTests {
    private let root: TemporaryFolder
    private let source: BackupSource
    private let backup: BackupFolder

    private static let light = "議事録/2027-04-12_2限_理科_m1.md"
    private static let lesson = "録音/2027-04-12_2限_理科_m1"

    init() throws {
        root = try TemporaryFolder()
        source = BackupSource(documents: root.url.appending(path: "Documents"), data: root.url.appending(path: "Data"))
        backup = BackupFolder(source: source, folder: root.url.appending(path: BackupFolder.name))
        try write(minutes("m1", "光"), BackupFolderTests.light)
        try write("{}", "\(BackupFolderTests.lesson)/lesson.json")
        try write("音声", "\(BackupFolderTests.lesson)/audio.m4a")
        try write("[\"- AI の文\"]", "データ/AI/m1.json")
        try write("{\"stopMargin\":5}", "データ/settings.json")
        // 写さないもの
        try write("{}", "データ/sync.json")
        try write("鍵", "データ/openai-key")
        try write("途中", "\(BackupFolderTests.lesson)/encoding.m4a")
    }

    private func minutes(_ id: String, _ title: String) -> String {
        MarkdownFile.text(for: Minutes(id: id, date: day("2027-04-12"), period: 2, subject: "理科", title: title, body: "本文"))
    }

    private func write(_ text: String, _ path: String) throws { try write(text, to: source.url(path)) }

    private func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file, options: .atomic)
    }

    private func text(_ file: URL) -> String? { try? String(contentsOf: file, encoding: .utf8) }
    private func copy(_ path: String) -> String? { text(backup.folder.appending(path: path)) }

    /// 写しのフォルダにあるファイル。ゴミ箱は日時を除く。
    private var copies: [String] {
        let all = FileManager.default.subpaths(atPath: backup.folder.path) ?? []
        return all.filter { !$0.hasSuffix(".DS_Store") && BackupSource.stamp(of: backup.folder.appending(path: $0)) != nil }.map { path in
            path.hasPrefix("ゴミ箱/") ? "ゴミ箱/" + path.split(separator: "/").dropFirst(2).joined(separator: "/") : path
        }.sorted()
    }

    private func save(_ record: inout BackupFolder.Record, busy: Set<String> = [], checksCopies: Bool = false) throws {
        var seen: Set<String> = []
        try backup.save(&record, seen: &seen, busy: busy, checksCopies: checksCopies)
        #expect(seen == Set(source.list().keys))
    }

    private func restore(_ names: Set<String> = [], record: BackupFolder.Record = .init(), deleted: Set<String> = []) -> BackupFolder.Restored {
        backup.restore(merging: names, deleted: deleted, record: record)
    }

    @Test func bringsEverythingBack() throws {
        var record = BackupFolder.Record()
        try save(&record)
        let paths = [
            "データ/AI/m1.json", "データ/settings.json", BackupFolderTests.light, "\(BackupFolderTests.lesson)/audio.m4a", "\(BackupFolderTests.lesson)/lesson.json",
        ]
        #expect(copies == paths.sorted())
        #expect(BackupFolder.isBackup(backup.folder))

        // アプリを消して入れ直す
        try FileManager.default.removeItem(at: source.documents)
        try FileManager.default.removeItem(at: source.data)
        let restored = restore(["settings.json", "homework.json"])
        #expect(restored.count == 4 && restored.failures == 0 && restored.outdated.isEmpty)
        #expect(restored.merged == ["settings.json": Data("{\"stopMargin\":5}".utf8)])
        #expect(text(source.url(BackupFolderTests.light)) == minutes("m1", "光"))
        #expect(text(source.url("\(BackupFolderTests.lesson)/audio.m4a")) == "音声")

        // 戻した後は、写し直すものも、ゴミ箱に入れるものもない
        var fresh = BackupFolder.Record()
        try save(&fresh)
        #expect(copies == paths.sorted())
        #expect(fresh.copies.count == 4)
    }

    @Test func keepsTheAppVersion() throws {
        var record = BackupFolder.Record()
        try save(&record)
        try write(minutes("m1", "光の性質"), BackupFolderTests.light)
        let restored = restore()
        #expect(restored.count == 0)
        // 別のアプリに入れた写しを選んだ時も、前の内容はゴミ箱に残る
        var fresh = BackupFolder.Record()
        try save(&fresh)
        #expect(copy(BackupFolderTests.light) == minutes("m1", "光の性質"))
        #expect(copies.contains("ゴミ箱/\(BackupFolderTests.light)"))
    }

    @Test func replacesOwnCopies() throws {
        var record = BackupFolder.Record()
        try save(&record)
        try write(minutes("m1", "光の性質"), BackupFolderTests.light)
        try save(&record)
        #expect(copy(BackupFolderTests.light) == minutes("m1", "光の性質"))
        #expect(!copies.contains { $0.hasPrefix("ゴミ箱/") })
        // 大きさが同じでも、書き直せば写す
        try write(minutes("m1", "音の性質"), BackupFolderTests.light)
        try save(&record)
        #expect(copy(BackupFolderTests.light) == minutes("m1", "音の性質"))
        // 録音のフォルダの中でも、置き換えた前のものを残すのは音声だけ
        for text in ["考えたこと", "考え直したこと"] {
            try write(text, "\(BackupFolderTests.lesson)/thinking.txt")
            try save(&record)
            #expect(copy("\(BackupFolderTests.lesson)/thinking.txt") == text)
        }
        #expect(!copies.contains { $0.hasPrefix("ゴミ箱/") })
        try write("別の音声", "\(BackupFolderTests.lesson)/audio.m4a")
        try save(&record)
        #expect(copies.contains("ゴミ箱/\(BackupFolderTests.lesson)/audio.m4a"))
    }

    /// 写しを開いているアプリが固まって返事をしなくても、待ち続けずに写す
    @Test func savesEvenIfAnotherAppIsStuck() throws {
        var record = BackupFolder.Record(), seen: Set<String> = []
        try save(&record)
        let info = "\(BackupFolderTests.lesson)/lesson.json", asked = Log<String>()
        try write(minutes("m1", "光の性質"), BackupFolderTests.light)
        try write("{\"title\":\"光\"}", info)
        let stuck = [BackupFolderTests.light, info].map { path in
            StuckPresenter(backup.folder.appending(path: path)) { asked.add(path) }
        }
        for presenter in stuck { NSFileCoordinator.addFilePresenter(presenter) }
        defer { for presenter in stuck { NSFileCoordinator.removeFilePresenter(presenter) } }
        let impatient = BackupFolder(source: source, folder: backup.folder, turns: BackupFolder.Turns(patience: 2))
        try impatient.save(&record, seen: &seen, checksCopies: false)
        #expect(copy(BackupFolderTests.light) == minutes("m1", "光の性質"))
        #expect(copy(info) == "{\"title\":\"光\"}")
        // 一度返事がなければ、次のファイルからは、相手に聞かずに写す。Mac が忙しいと、最初の相手に聞く前に時間がたつこともある。
        #expect(impatient.turns.gaveUp && !asked.values.contains(info))
    }

    @Test func movesDeletedFilesToTheTrash() throws {
        var record = BackupFolder.Record()
        try save(&record)
        for path in [BackupFolderTests.light, "\(BackupFolderTests.lesson)/audio.m4a", "\(BackupFolderTests.lesson)/lesson.json"] {
            try FileManager.default.removeItem(at: source.url(path))
        }
        // 消したと分かっているものだけを片付ける
        record.deleted = [BackupFolderTests.light, "\(BackupFolderTests.lesson)/audio.m4a"]
        let restored = restore(record: record)
        #expect(restored.count == 1)
        #expect(text(source.url("\(BackupFolderTests.lesson)/lesson.json")) == "{}")
        try save(&record)
        #expect(record.deleted.isEmpty)
        #expect(copies.filter { !$0.hasPrefix("データ/") } == [
            "ゴミ箱/\(BackupFolderTests.light)", "ゴミ箱/\(BackupFolderTests.lesson)/audio.m4a", "\(BackupFolderTests.lesson)/lesson.json",
        ].sorted())
    }

    @Test func emptiesTheOldTrash() throws {
        for name in ["2027-03-01 10.00.00", "2027-04-01 10.00.00", "自分のメモ"] { try write("古い", to: backup.folder.appending(path: "ゴミ箱/\(name)/a.md")) }
        backup.emptyTrash(on: day("2027-04-12"))
        let left = try FileManager.default.contentsOfDirectory(atPath: backup.folder.appending(path: "ゴミ箱").path)
        #expect(Set(left) == ["2027-04-01 10.00.00", "自分のメモ"])
    }

    /// 科目を変えるとファイルの名前も変わる。前の名前の写しから、同じ議事録を二重に戻さない。
    @Test func noticesRenamedMinutes() throws {
        var record = BackupFolder.Record()
        try save(&record)
        try FileManager.default.moveItem(at: source.url(BackupFolderTests.light), to: source.url("議事録/2027-04-12_2限_数学_m1.md"))
        let restored = restore()
        #expect(restored.count == 0 && restored.outdated == [BackupFolderTests.light])
        // アプリで消し、まだサーバーに伝えていないものも戻さない
        try FileManager.default.removeItem(at: source.url("議事録/2027-04-12_2限_数学_m1.md"))
        let again = restore(deleted: ["m1"])
        #expect(again.count == 0 && again.outdated == [BackupFolderTests.light])
    }

    @Test func neverReplacesAGoodCopyWithABrokenFile() throws {
        var record = BackupFolder.Record()
        try save(&record)
        try write("こわれた", BackupFolderTests.light)
        try write("{", "データ/settings.json")
        try save(&record)
        #expect(copy(BackupFolderTests.light) == minutes("m1", "光"))
        #expect(copy("データ/settings.json") == "{\"stopMargin\":5}")
    }

    @Test func repairsMissingCopies() throws {
        var record = BackupFolder.Record()
        try save(&record)
        try FileManager.default.removeItem(at: backup.folder)
        try save(&record)
        #expect(copy(BackupFolderTests.light) == minutes("m1", "光"))
        // 「ファイル」の側で書き換えられていたら、それも残した上で写し直す
        try write("別の内容", to: backup.folder.appending(path: BackupFolderTests.light))
        try save(&record, checksCopies: true)
        #expect(copy(BackupFolderTests.light) == minutes("m1", "光"))
        #expect(copies.contains("ゴミ箱/\(BackupFolderTests.light)"))
    }

    @Test func dropsTheRawRecordingOnceEncoded() throws {
        let raw = "\(BackupFolderTests.lesson)/audio.caf", encoded = "\(BackupFolderTests.lesson)/audio.m4a"
        try FileManager.default.removeItem(at: source.url(encoded))
        try write("圧縮する前の音声", raw)
        var record = BackupFolder.Record()
        // 録音中の授業には触らない
        try save(&record, busy: ["2027-04-12_2限_理科_m1"])
        #expect(!copies.contains { $0.hasPrefix("録音/") })
        try save(&record)
        #expect(copies.contains(raw))
        try write("音声", encoded)
        try FileManager.default.removeItem(at: source.url(raw))
        record.deleted = [raw]
        try save(&record)
        #expect(copies.contains(encoded))
        #expect(!copies.contains { $0.hasSuffix("audio.caf") })
    }

    @Test func sharesTheModelFile() throws {
        let model = source.data.appending(path: "Models/LFM"), weights = Data((0..<100_000).map { UInt8(truncatingIfNeeded: $0 * 7) })
        try FileManager.default.createDirectory(at: model, withIntermediateDirectories: true)
        try weights.write(to: model.appending(path: "model.llw"))
        try write("{}", "データ/homework.json")
        #expect(backup.saveModel(model))
        #expect(!backup.saveModel(model))
        try FileManager.default.removeItem(at: model)
        #expect(backup.restoreModel(to: model))
        #expect(try Data(contentsOf: model.appending(path: "model.llw")) == weights)
        backup.dropModel(model)
        try FileManager.default.removeItem(at: model)
        #expect(!backup.restoreModel(to: model))
    }
}

/// ファイルを開いたまま固まったアプリの代わり。順番を空けるように頼まれても、返事をしない。
private final class StuckPresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let onAsk: @Sendable () -> Void

    init(_ file: URL, onAsk: @escaping @Sendable () -> Void) {
        presentedItemURL = file
        self.onAsk = onAsk
    }

    func relinquishPresentedItem(toWriter writer: @escaping ((() -> Void)?) -> Void) { onAsk() }
}

@Suite struct BackupPlaceTests {
    @Test func findsTheFolderAgain() throws {
        let root = try TemporaryFolder()
        let picked = root.url.appending(path: "学校", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: picked, withIntermediateDirectories: true)
        var place = try BackupPlace(picked: picked)
        #expect(place.label.hasSuffix("学校 › 授業議事録"))
        try place.use { try Data("a".utf8).write(to: $0.appending(path: "a.txt")) }
        #expect(FileManager.default.fileExists(atPath: picked.appending(path: "授業議事録/a.txt").path))

        // 覚えておいた場所は、読み直しても、フォルダを移しても使える
        place = try JSONDecoder().decode(BackupPlace.self, from: JSONEncoder().encode(place))
        let moved = root.url.appending(path: "二学期", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: picked, to: moved)
        let text = try place.use { try String(contentsOf: $0.appending(path: "a.txt"), encoding: .utf8) }
        #expect(text == "a")
        #expect(place.label.hasSuffix("二学期 › 授業議事録"))

        // 前の写しを選んだ時は、その中にもう 1 つ作らない
        var same = try BackupPlace(picked: moved.appending(path: "授業議事録", directoryHint: .isDirectory))
        let found = try same.use { $0.lastPathComponent }
        #expect(found == "授業議事録")
        #expect(!FileManager.default.fileExists(atPath: moved.appending(path: "授業議事録/授業議事録").path))

        try FileManager.default.removeItem(at: moved)
        #expect(throws: BackupPlace.Failure.lost) { try place.use { _ in } }
    }

    /// アプリのフォルダは、そのアプリを消すと一緒に消えるので選ばせない
    @Test func refusesFoldersInsideApps() throws {
        let root = try TemporaryFolder()
        let folder = root.url.appending(path: "Containers/Data/Application/A/Documents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(throws: BackupPlace.Failure.inApp) { try BackupPlace(picked: folder) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}

@MainActor @Suite struct RestoredLibraryTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    @Test func takesInRestoredFiles() throws {
        let library = try Library(documents: folder.url.appending(path: "Documents"), data: folder.url.appending(path: "Data"))
        // 入れ直した後、名前の記録がないうちに、サーバーから取り直した
        try library.apply(Minutes(id: "m1", date: day("2027-04-12"), subject: "理科", title: "光", body: "［名前1］さんが答えた"))
        try library.apply(Homework(id: "h1", subject: "理科", text: "［名前2］先生に出す"))
        try library.updateNames { $0.add("鈴木") }

        let file = folder.url.appending(path: "Documents/Minutes/2027-04-13_社会_m2.md")
        try Data(MarkdownFile.text(for: Minutes(id: "m2", date: day("2027-04-13"), subject: "社会", title: "荘園", body: "本文")).utf8).write(to: file)
        var names = NameBook()
        names.add("田中")
        names.add("佐藤")
        let homework = ["h1": Homework(id: "h1", subject: "理科", text: "佐藤先生に出す", done: true), "h2": Homework(id: "h2", subject: "社会", text: "ワーク")]
        try library.absorb(homework: homework, names: names)

        #expect(library.minutes["m1"]?.body == "田中さんが答えた")
        #expect(library.minutes["m2"]?.title == "荘園")
        #expect(library.homework["h1"]?.text == "佐藤先生に出す" && library.homework["h1"]?.done == false)
        #expect(library.homework["h2"]?.text == "ワーク")
        // 送信済みの文章に合うよう、前の番号を変えない
        #expect(library.names.entries.map(\.text) == ["田中", "佐藤", "鈴木"])
        #expect(library.sync.minutes["m2"]?.dirty == true && library.sync.homework["h2"]?.dirty == true)

        // もう一度読んでも変わらない
        let again = try Library(documents: folder.url.appending(path: "Documents"), data: folder.url.appending(path: "Data"))
        #expect(again.minutes == library.minutes && again.homework == library.homework && again.names == library.names)
    }

    @Test func mergesNameBooks() {
        var old = NameBook(), new = NameBook()
        old.add("田中")
        old.add("佐藤")
        new.add("田中")
        #expect(old.merged(with: new) == old)
        new.add("佐藤")
        new.add("鈴木")
        new.remove(1)
        #expect(old.merged(with: new) == new)
        #expect(NameBook().merged(with: new) == new)
    }

    @Test func readsRestoredLessons() throws {
        let store = try LessonStore(documents: folder.url)
        try store.save(Lesson(id: "l1", date: day("2027-04-12"), subject: "理科", startedAt: Date()))
        let other = folder.url.appending(path: "Recordings/2027-04-13_社会_l2")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try JSONFile.write(Lesson(id: "l2", date: day("2027-04-13"), subject: "社会", startedAt: Date()), to: other.appending(path: "lesson.json"))
        try store.load()
        #expect(Set(store.lessons.keys) == ["l1", "l2"])
        #expect(store.folderName("l2") == "2027-04-13_社会_l2")
    }
}
