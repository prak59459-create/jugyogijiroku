import Foundation

/// アプリを入れ直した時に、写しから本当に戻るかを確かめる。
/// 空のアプリに見立てた一時的なフォルダへ、入れ直した時と同じやり方で戻し、今のデータと比べる。
public struct BackupRehearsal: Codable, Equatable, Sendable {
    /// 確かめる間隔（日）
    public static let interval = 30

    public var date = Date()
    /// 戻った数
    public var minutes = 0
    public var lessons = 0
    public var homework = 0
    /// アプリにあるのに、戻らなかったものの数
    public var missing = 0
    /// 読めなかったファイルの数
    public var failures = 0

    public var isGood: Bool { missing == 0 && failures == 0 }

    public var label: String {
        let found = "議事録 \(minutes) 件、授業 \(lessons) 件、宿題 \(homework) 件"
        if isGood { return "\(found)が、元に戻ることを確かめました。" }
        return "\(found)は戻りますが、戻らないものが \(missing + failures) 件あります。「今すぐ保存」を押してから、もう一度確かめてください。"
    }

    /// deleted は、アプリで消したと分かっている議事録の id
    public static func run(_ backup: BackupFolder, deleted: Set<String>, record: BackupFolder.Record) throws -> BackupRehearsal {
        let folder = FileManager.default.temporaryDirectory.appending(path: "rehearsal-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let empty = BackupSource(documents: folder.appending(path: "Documents"), data: folder.appending(path: "Data"))
        try FileManager.default.createDirectory(at: empty.data, withIntermediateDirectories: true)
        var copy = backup
        copy.source = empty
        let restored = copy.restore(merging: Set(BackupSource.merged), deleted: deleted, record: record, bringsAudio: false)
        for (name, data) in restored.merged { try data.write(to: empty.data.appending(path: name)) }

        let old = Contents(backup.source), new = Contents(empty)
        var result = BackupRehearsal(minutes: new.minutes.count, lessons: new.lessons.count, homework: new.homework.count, failures: restored.failures)
        result.missing = old.minutes.subtracting(new.minutes).count + old.lessons.subtracting(new.lessons).count + old.homework.subtracting(new.homework).count
        return result
    }

    /// 中にあるものの id
    private struct Contents {
        var minutes: Set<String> = []
        var lessons: Set<String> = []
        var homework: Set<String> = []

        init(_ source: BackupSource) {
            for path in source.list().keys {
                if path.hasPrefix(BackupSource.minutes) {
                    let text = try? String(contentsOf: source.url(path), encoding: .utf8)
                    if let item = text.flatMap({ MarkdownFile.minutes(from: $0) }) { minutes.insert(item.id) }
                } else if path.hasSuffix("/lesson.json") {
                    if let lesson = try? JSONFile.read(Lesson.self, at: source.url(path)) { lessons.insert(lesson.id) }
                }
            }
            let items = try? JSONFile.read([String: Homework].self, at: source.url("\(BackupSource.others)/homework.json"))
            homework = Set((items ?? [:]).keys)
        }
    }
}
