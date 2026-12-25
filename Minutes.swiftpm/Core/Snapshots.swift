import Foundation
import MinutesEngine

/// 1 日 1 回、データをまるごと控えておく所。
/// 同じ iPad の中ではファイルの中身を共有するので、変わっていない分は、控えても容量が増えない。
public struct Snapshots: Sendable {
    public static let folder = "Snapshots"
    /// 残しておく日数
    public static let keptDays = 14

    /// 控えと今とで、違う所
    public struct Difference: Sendable {
        public struct Item: Identifiable, Sendable {
            public var minutes: Minutes
            /// 今はもうない
            public var isGone: Bool
            public var id: String { minutes.id }
        }

        /// 控えた後に、変えたか消した議事録
        public var minutes: [Item] = []
        /// 控えた後に消した録音のフォルダの名前
        public var lessons: [String] = []
        /// 控えた後に変わった文字起こし（録音のフォルダの名前）
        public var transcripts: [String] = []
        /// 控えた後に、変えたか消した宿題の数
        public var homework = 0
        /// 控えた後に消したカードの数
        public var cards = 0
        public var hasSettings = false

        public var isEmpty: Bool { minutes.isEmpty && lessons.isEmpty && transcripts.isEmpty && homework == 0 && cards == 0 && !hasSettings }
    }

    public var source: BackupSource

    public init(source: BackupSource) {
        self.source = source
    }
    public var root: URL { source.data.appending(path: Snapshots.folder, directoryHint: .isDirectory) }

    /// 新しい順。1 日 1 回の控えは日付、元に戻す前の控えは日付と時刻が名前になる。
    public func names() -> [String] {
        BackupSource.contents(root).filter { Day(String($0.prefix(10))) != nil }.sorted(by: >)
    }

    public static func label(_ name: String) -> String {
        guard let day = Day(String(name.prefix(10))) else { return name }
        let time = name.dropFirst(11)
        return time.isEmpty ? day.label : "\(day.label) \(time.prefix(2)):\(time.dropFirst(2)) 元に戻す前"
    }

    /// 元に戻す前に取る控えの名前
    public static func name(before date: Date = Date()) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return "\(Day(date)) \(String(format: "%02d%02d", parts.hour ?? 0, parts.minute ?? 0))"
    }

    public func url(_ path: String, in name: String) -> URL { root.appending(path: name, directoryHint: .isDirectory).appending(path: path) }

    // MARK: 控える

    /// 同じ名前の控えがあれば、何もしない
    public func take(_ name: String) throws {
        let target = root.appending(path: name, directoryHint: .isDirectory)
        guard !BackupSource.exists(target) else { return }
        let temporary = root.appending(path: ".taking", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: temporary)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        // iPad 全体のバックアップの容量は使わない
        var folder = root, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        // 圧縮する前の録音は大きく、すぐに圧縮したものに替わるので、控えない
        for path in source.list().keys where !path.hasSuffix(BackupSource.recording) {
            let copy = temporary.appending(path: path)
            try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try FileManager.default.copyItem(at: source.url(path), to: copy)
            } catch {
                // 控えている間に、アプリが名前を変えたか消した
                if BackupSource.exists(source.url(path)) { throw error }
            }
        }
        try FileManager.default.moveItem(at: temporary, to: target)
    }

    /// 古い控えを消す
    public func clean(on today: Day = Day()) {
        for name in names() {
            guard let day = Day(String(name.prefix(10))), day.days(until: today) > Snapshots.keptDays else { continue }
            try? FileManager.default.removeItem(at: root.appending(path: name))
        }
    }

    // MARK: 見比べる

    /// 控えた議事録
    public func minutes(in name: String) -> [Minutes] {
        BackupSource.contents(url(BackupSource.minutes, in: name)).filter { $0.hasSuffix(".md") }.compactMap { file -> Minutes? in
            guard let text = try? String(contentsOf: url("\(BackupSource.minutes)/\(file)", in: name), encoding: .utf8) else { return nil }
            return MarkdownFile.minutes(from: text)
        }
    }

    /// 控えた JSON のファイル
    public func read<T: Decodable>(_ type: T.Type, _ file: String, in name: String) -> T? {
        guard let data = try? Data(contentsOf: url("\(BackupSource.others)/\(file)", in: name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// 控えた後に、変わったものと消したもの。後から増えたものは入れない。
    public func difference(in name: String, minutes now: [String: Minutes], homework: [String: Homework], study: StudyData, folders: Set<String>) -> Difference {
        var result = Difference()
        result.minutes = minutes(in: name).filter { now[$0.id] != $0 }.map { Difference.Item(minutes: $0, isGone: now[$0.id] == nil) }
            .sorted { ($0.minutes.date, $0.minutes.period ?? 0) > ($1.minutes.date, $1.minutes.period ?? 0) }
        for lesson in BackupSource.contents(url(BackupSource.recordings, in: name)).sorted() {
            guard folders.contains(lesson) else {
                result.lessons.append(lesson)
                continue
            }
            let path = "\(BackupSource.recordings)/\(lesson)/transcript.json"
            if let old = try? Data(contentsOf: url(path, in: name)), old != (try? Data(contentsOf: source.url(path))) { result.transcripts.append(lesson) }
        }
        let oldHomework = read([String: Homework].self, "homework.json", in: name) ?? [:]
        result.homework = oldHomework.filter { id, old in
            var old = old
            old.id = id
            return homework[id] != old
        }.count
        let oldCards = read(StudyData.self, "study.json", in: name)?.cards ?? [:]
        result.cards = oldCards.keys.filter { study.cards[$0] == nil }.count
        let settings = "\(BackupSource.others)/settings.json"
        if let old = try? Data(contentsOf: url(settings, in: name)) { result.hasSettings = old != (try? Data(contentsOf: source.url(settings))) }
        return result
    }

    // MARK: 戻す

    /// 録音のフォルダを戻す。今ある音声には触らない。
    public func bringBack(lesson: String, in name: String) throws {
        let from = url("\(BackupSource.recordings)/\(lesson)", in: name), to = source.url("\(BackupSource.recordings)/\(lesson)")
        try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        for file in BackupSource.contents(from) {
            let target = to.appending(path: file)
            if BackupSource.exists(target) {
                guard file != BackupSource.encoded else { continue }
                _ = try FileManager.default.replaceItemAt(target, withItemAt: copy(from.appending(path: file)))
            } else {
                try FileManager.default.copyItem(at: from.appending(path: file), to: target)
            }
        }
    }

    /// なくなった写真やプリントを戻す
    public func bringBackAttachments(in name: String) throws {
        let folder = "\(BackupSource.others)/Attachments"
        for lesson in BackupSource.contents(url(folder, in: name)) {
            let to = source.url("\(folder)/\(lesson)")
            guard !BackupSource.exists(to) else { continue }
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url("\(folder)/\(lesson)", in: name), to: to)
        }
    }

    /// 置き換えに使う、一時的な写し
    private func copy(_ file: URL) throws -> URL {
        let temporary = root.appending(path: ".\(UUID().uuidString)")
        try FileManager.default.copyItem(at: file, to: temporary)
        return temporary
    }
}
