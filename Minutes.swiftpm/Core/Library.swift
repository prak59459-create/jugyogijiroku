import Foundation
import MinutesEngine
import Observation

public enum RecordKind: String, Codable, CaseIterable, Sendable {
    case minutes, homework
}

/// 1件ごとの同期の状態
public struct SyncMeta: Codable, Equatable {
    /// サーバーで最後に確認した版。0 は未送信。
    public var version = 0
    var dirty = false
    /// 端末で削除し、まだサーバーに伝えていない
    public var deleted = false
    /// AI が削除を求めている
    public var deleteRequested = false
}

public struct SyncState: Codable, Equatable {
    var cursor = 0
    public var minutes: [String: SyncMeta] = [:]
    public var homework: [String: SyncMeta] = [:]

    public subscript(kind: RecordKind, id: String) -> SyncMeta? {
        get { kind == .minutes ? minutes[id] : homework[id] }
        set {
            if kind == .minutes { minutes[id] = newValue } else { homework[id] = newValue }
        }
    }
}

/// 議事録と宿題の保管場所。議事録は Markdown、ほかは JSON で保存する。
@MainActor @Observable
public final class Library {
    public private(set) var minutes: [String: Minutes] = [:]
    public private(set) var homework: [String: Homework] = [:]
    public private(set) var sync = SyncState()
    public private(set) var names = NameBook()
    /// 読めなかったファイルの名前
    public private(set) var unreadable: [String] = []

    /// 変更があった時に呼ぶ（同期の予約に使う）
    @ObservationIgnored public var onChange: () -> Void = {}

    @ObservationIgnored private var files: [String: URL] = [:]
    @ObservationIgnored private let minutesFolder: URL
    @ObservationIgnored private let dataFolder: URL

    public init(documents: URL, data: URL) throws {
        minutesFolder = documents.appending(path: "Minutes", directoryHint: .isDirectory)
        dataFolder = data
        for folder in [minutesFolder, dataFolder, aiFolder] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        sync = load(SyncState.self, "sync") ?? SyncState()
        names = load(NameBook.self, "names") ?? NameBook()
        homework = load([String: Homework].self, "homework") ?? [:]
        for id in homework.keys { homework[id]?.id = id }
        try loadMinutes()
        repairSync()
    }

    private func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        let (value, broken) = JSONFile.readOrSetAside(type, at: file(name))
        if broken { unreadable.append("\(name).json") }
        return value
    }

    /// 同期の記録と実際のファイルを合わせる
    private func repairSync() {
        // 記録のないものは送り直す。サーバーと同じ内容なら衝突しない。
        for id in minutes.keys where sync[.minutes, id] == nil { sync[.minutes, id] = SyncMeta(dirty: true) }
        for id in homework.keys where sync[.homework, id] == nil { sync[.homework, id] = SyncMeta(dirty: true) }
        // ファイルがなくなったものはサーバーから取り直す
        let lost = sync.minutes.filter { !$0.value.deleted && minutes[$0.key] == nil }.keys
        let lostHomework = sync.homework.filter { !$0.value.deleted && homework[$0.key] == nil }.keys
        guard !lost.isEmpty || !lostHomework.isEmpty else { return }
        for id in lost { sync[.minutes, id] = nil }
        for id in lostHomework { sync[.homework, id] = nil }
        sync.cursor = 0
    }

    private var aiFolder: URL { dataFolder.appending(path: "AI", directoryHint: .isDirectory) }
    private func file(_ name: String) -> URL { dataFolder.appending(path: "\(name).json") }

    private func loadMinutes() throws {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let urls = try FileManager.default.contentsOfDirectory(at: minutesFolder, includingPropertiesForKeys: keys)
        let dated = urls.filter { $0.pathExtension == "md" }.map { url -> (url: URL, date: Date) in
            (url, (try? url.resourceValues(forKeys: Set(keys)))?.contentModificationDate ?? .distantPast)
        }
        var found = minutes, places = files
        // 古い順に読み、同じ id が2つあれば新しい方を使う
        for (url, _) in dated.sorted(by: { $0.date < $1.date }) {
            guard let text = try? String(contentsOf: url, encoding: .utf8), let item = MarkdownFile.minutes(from: text) else {
                unreadable.append(url.lastPathComponent)
                continue
            }
            found[item.id] = item
            places[item.id] = url
        }
        minutes = found
        files = places
    }

    /// 保存先から戻ったファイルを読み、宿題と名前も戻す。同じものがあれば、今ある方を使う。
    public func absorb(homework old: [String: Homework], names oldNames: NameBook) throws {
        unreadable.removeAll { $0.hasSuffix(".md") }
        try loadMinutes()
        for (id, item) in old where homework[id] == nil && sync[.homework, id]?.deleted != true {
            homework[id] = item
            homework[id]?.id = id
        }
        // 名前の記録がない間にサーバーから取り直した文には、名前の印がそのまま残っている
        for item in minutes.values where item.unmasked(by: oldNames) != item { try write(item.unmasked(by: oldNames)) }
        homework = homework.mapValues { $0.unmasked(by: oldNames) }
        try writeHomework()
        repairSync()
        try writeSync()
        try updateNames { $0 = oldNames.merged(with: $0) }
        onChange()
    }

    // MARK: 端末での変更

    /// 保存し、次の同期で送る。AI が書いた本文なら byAI を true にする。
    public func save(_ item: Minutes, byAI: Bool = false) throws {
        guard minutes[item.id] != item else { return }
        try markDirty(.minutes, item.id)
        if byAI { try rememberAILines(in: item) }
        try write(item)
        try reconcileHomework(with: item)
        onChange()
    }

    /// 一部だけを AI が書き直した時。書き直した行を、AI が書いた行に足す。
    public func save(_ item: Minutes, addingAILines added: Set<String>) throws {
        guard minutes[item.id] != item else { return }
        try markDirty(.minutes, item.id)
        try writeAILines((aiLines(item.id) ?? []).union(added), id: item.id)
        try write(item)
        try reconcileHomework(with: item)
        onChange()
    }

    /// 時刻などの書き方だけを、1 行ずつ直す。AI が書いた行の記録もそろえる。
    public func rewrite(_ id: String, _ change: (String) -> String) throws {
        guard var item = minutes[id] else { return }
        item.body = item.body.components(separatedBy: "\n").map(change).joined(separator: "\n")
        guard item != minutes[id] else { return }
        if let lines = aiLines(id) { try writeAILines(Set(lines.map { MinutesText.lineKey(change($0)) }), id: id) }
        try save(item)
    }

    public func save(_ item: Homework) throws {
        guard homework[item.id] != item else { return }
        try markDirty(.homework, item.id)
        homework[item.id] = item
        try writeHomework()
        onChange()
    }

    public func delete(_ kind: RecordKind, id: String) throws {
        if let meta = sync[kind, id], meta.version > 0 {
            sync[kind, id] = SyncMeta(version: meta.version, dirty: true, deleted: true)
        } else {
            sync[kind, id] = nil
        }
        try writeSync()
        try remove(kind, id: id)
        onChange()
    }

    private func reconcileHomework(with item: Minutes) throws {
        // 衝突で残した写しからは、宿題を二重に作らない
        guard item.conflictOf == nil else { return }
        let changes = HomeworkExtractor.reconcile(item, with: homework.values.filter { $0.minutesId == item.id })
        for item in changes.save { try save(item) }
        for id in changes.remove { try delete(.homework, id: id) }
    }

    /// 名前を変えると送る内容も変わる。変わった分だけ送り直す。
    public func updateNames(_ change: (inout NameBook) -> Void) throws {
        let old = names
        var new = names
        change(&new)
        guard new != old else { return }
        for item in minutes.values where item.masked(by: old) != item.masked(by: new) { sync[.minutes, item.id]?.dirty = true }
        for item in homework.values where item.masked(by: old) != item.masked(by: new) { sync[.homework, item.id]?.dirty = true }
        names = new
        try writeSync()
        try JSONFile.write(names, to: file("names"))
        onChange()
    }

    // MARK: 同期から使う

    var dirtyItems: [(kind: RecordKind, id: String)] {
        let minutes = sync.minutes.filter(\.value.dirty).keys.sorted().map { (kind: RecordKind.minutes, id: $0) }
        return minutes + sync.homework.filter(\.value.dirty).keys.sorted().map { (kind: RecordKind.homework, id: $0) }
    }

    func updateSync(_ change: (inout SyncState) -> Void) throws {
        change(&sync)
        try writeSync()
    }

    /// 別のサーバーにつなぐ時、すべてを未送信に戻す
    public func resetSync() throws {
        sync = SyncState()
        repairSync()
        try writeSync()
    }

    /// 衝突した記録に、サーバーが付けた新しい id を付け直す
    func rename(_ kind: RecordKind, from old: String, to new: String) throws {
        switch kind {
        case .minutes:
            guard var item = minutes[old] else { return }
            item.id = new
            item.conflictOf = old
            if let lines = aiLines(old) { try writeAILines(lines, id: new) }
            try write(item)
        case .homework:
            guard var item = homework[old] else { return }
            item.id = new
            item.conflictOf = old
            homework[new] = item
        }
        try remove(kind, id: old)
        if kind == .homework { try writeHomework() }
    }

    /// サーバーから届いた内容をそのまま反映する。byAI なら、前の本文を残して元に戻せるようにする。
    public func apply(_ item: Minutes, byAI: Bool = false) throws {
        // 届いた変更は AI が書いたもの。手で書いた行はそのまま残る。
        let before = minutes[item.id]
        let old = MinutesText.lineKeys(before?.body ?? "")
        let memo = MinutesText.lineKeys(MinutesText.memo(in: item.body))
        let new = MinutesText.lineKeys(item.body).subtracting(old).subtracting(memo)
        if !new.isEmpty { try writeAILines(new.union(aiLines(item.id) ?? []), id: item.id) }
        if byAI, let before, before.body != item.body || before.title != item.title {
            // 続けて直された時は、最初の本文に戻せるようにする
            let first = aiRevision(item.id)
            let revision = AIRevision(title: first?.title ?? before.title, body: first?.body ?? before.body, at: Date(), changed: new.union(first?.changed ?? []))
            try JSONFile.write(revision, to: revisionFile(item.id))
        }
        try write(item)
    }

    // MARK: AI が直す前の本文

    private func revisionFile(_ id: String) -> URL { aiFolder.appending(path: "\(id).before.json") }

    /// AI が MCP で直す前の本文。直されていなければ nil。
    public func aiRevision(_ id: String) -> AIRevision? { try? JSONFile.read(AIRevision.self, at: revisionFile(id)) }

    /// AI が直す前に戻す。戻した本文はサーバーにも送る。
    public func undoAIRevision(_ id: String) throws {
        guard let revision = aiRevision(id), var item = minutes[id] else { return }
        // 戻す間に自分で書いたメモは残す
        item.body = MinutesText.settingMemo(MinutesText.memo(in: item.body), in: revision.body)
        item.title = revision.title
        try save(item)
        try writeAILines((aiLines(id) ?? []).subtracting(revision.changed), id: id)
        try? FileManager.default.removeItem(at: revisionFile(id))
        onChange()
    }

    /// AI の直しをそのまま使う
    public func keepAIRevision(_ id: String) {
        try? FileManager.default.removeItem(at: revisionFile(id))
        onChange()
    }

    public func apply(_ item: Homework) throws {
        homework[item.id] = item
        try writeHomework()
    }

    /// 同期の記録には触れずに中身だけを消す
    public func remove(_ kind: RecordKind, id: String) throws {
        switch kind {
        case .minutes:
            if let url = files[id], FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            try? FileManager.default.removeItem(at: aiFile(id))
            try? FileManager.default.removeItem(at: revisionFile(id))
            files[id] = nil
            minutes[id] = nil
        case .homework:
            homework[id] = nil
            try writeHomework()
        }
    }

    // MARK: AI が書いた行

    private func aiFile(_ id: String) -> URL { aiFolder.appending(path: "\(id).json") }

    /// AI が書いた行。記録がなければ nil。
    public func aiLines(_ id: String) -> Set<String>? {
        (try? JSONFile.read([String].self, at: aiFile(id))).map { Set($0) }
    }

    private func writeAILines(_ lines: Set<String>, id: String) throws {
        try JSONFile.write(lines.sorted(), to: aiFile(id))
    }

    private func rememberAILines(in item: Minutes) throws {
        let memo = MinutesText.lineKeys(MinutesText.memo(in: item.body))
        try writeAILines(MinutesText.lineKeys(item.body).subtracting(memo), id: item.id)
    }

    // MARK: 書き込み

    private func markDirty(_ kind: RecordKind, _ id: String) throws {
        // 本文より先に「未送信」を記録する。途中で落ちても、同じ内容を送り直すだけで済む。
        var meta = sync[kind, id] ?? SyncMeta()
        meta.dirty = true
        meta.deleted = false
        sync[kind, id] = meta
        try writeSync()
    }

    private func write(_ item: Minutes) throws {
        let url = minutesFolder.appending(path: MarkdownFile.name(for: item))
        try Data(MarkdownFile.text(for: item).utf8).write(to: url, options: .atomic)
        if let old = files[item.id], old.lastPathComponent != url.lastPathComponent { try? FileManager.default.removeItem(at: old) }
        files[item.id] = url
        minutes[item.id] = item
    }

    private func writeHomework() throws { try JSONFile.write(homework, to: file("homework")) }
    private func writeSync() throws { try JSONFile.write(sync, to: file("sync")) }
}

extension Minutes {
    public func masked(by names: NameBook) -> Minutes {
        var item = self
        item.title = names.mask(title)
        item.body = names.mask(body)
        return item
    }

    func unmasked(by names: NameBook) -> Minutes {
        var item = self
        item.title = names.unmask(title)
        item.body = names.unmask(body)
        return item
    }
}

extension Homework {
    public func masked(by names: NameBook) -> Homework {
        var item = self
        item.text = names.mask(text)
        return item
    }

    func unmasked(by names: NameBook) -> Homework {
        var item = self
        item.text = names.unmask(text)
        return item
    }
}

public enum JSONFile {
    public static func read<T: Decodable>(_ type: T.Type, at url: URL) throws -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    /// 壊れたファイルは消さずに名前を変えて残す
    public static func readOrSetAside<T: Decodable>(_ type: T.Type, at url: URL) -> (value: T?, broken: Bool) {
        do {
            return (try read(type, at: url), false)
        } catch {
            try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("\(Int(Date().timeIntervalSince1970)).broken"))
            return (nil, true)
        }
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}

/// AI が MCP で直す前の本文と、直された行
public struct AIRevision: Codable, Equatable {
    public var title: String
    public var body: String
    public var at: Date
    /// 直された行（MinutesText.lineKey）
    public var changed: Set<String>
}
