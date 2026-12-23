import Foundation

/// 外に写すファイル。場所は、保存先のフォルダの中での場所で表す（「議事録/2027-04-12_2限_理科_….md」など）。
struct BackupSource: Sendable {
    /// ファイルの大きさと、最後に変えた日時
    struct Stamp: Codable, Equatable, Sendable {
        var size: Int
        var modified: Date
    }

    static let minutes = "議事録", recordings = "録音", others = "データ"
    static let recording = "audio.caf", encoded = "audio.m4a"
    /// 1 つにまとまっているので、戻す時は置き換えずに中身を混ぜるもの
    static let merged = ["settings.json", "homework.json", "names.json", "typing.json", "study.json", "extras.json"]

    var documents: URL
    var data: URL

    func url(_ path: String) -> URL {
        let parts = path.split(separator: "/", maxSplits: 1).map { String($0) }
        let root: URL
        switch parts[0] {
        case BackupSource.minutes: root = documents.appending(path: "Minutes")
        case BackupSource.recordings: root = documents.appending(path: "Recordings")
        default: root = data
        }
        return parts.count > 1 ? root.appending(path: parts[1]) : root
    }

    func list() -> [String: Stamp] { BackupSource.list(url) }

    /// サーバーとの同期の記録、鍵、書きかけや壊れたファイルは入れない
    static func list(_ url: (String) -> URL) -> [String: Stamp] {
        var found: [String: Stamp] = [:]
        func add(_ path: String) { found[path] = stamp(of: url(path)) }
        for name in contents(url(minutes)) where name.hasSuffix(".md") { add("\(minutes)/\(name)") }
        for lesson in contents(url(recordings)) {
            for name in ["lesson.json", "transcript.json", "thinking.txt", encoded, recording] { add("\(recordings)/\(lesson)/\(name)") }
        }
        for name in merged { add("\(others)/\(name)") }
        for name in contents(url("\(others)/AI")) where name.hasSuffix(".json") { add("\(others)/AI/\(name)") }
        // 板書やプリントの写真、PDF、手書き
        for lesson in contents(url("\(others)/Attachments")) {
            for name in contents(url("\(others)/Attachments/\(lesson)")) { add("\(others)/Attachments/\(lesson)/\(name)") }
        }
        return found
    }

    /// なければ nil。iCloud に上がっていて中身がこの iPad にない時は、大きさが -1 になることがある。
    static func stamp(of file: URL) -> Stamp? {
        var file = file
        // 前に調べた時の値が残っていることがある
        file.removeAllCachedResourceValues()
        guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]) else {
            let placeholder = file.deletingLastPathComponent().appending(path: ".\(file.lastPathComponent).icloud")
            return exists(placeholder) ? Stamp(size: -1, modified: .distantPast) : nil
        }
        guard values.isRegularFile == true else { return nil }
        return Stamp(size: values.fileSize ?? 0, modified: values.contentModificationDate ?? .distantPast)
    }

    static func exists(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }

    static func contents(_ folder: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap { name in
            guard name.hasPrefix(".") else { return name }
            return name.hasSuffix(".icloud") ? String(name.dropFirst().dropLast(7)) : nil
        }
    }
}

/// アプリの外に置く写し。アプリのデータと同じファイルを、利用者が選んだフォルダに置いておく。
/// アプリを消しても残り、入れ直した時や新しい iPad では、ここから元に戻す。
struct BackupFolder: Sendable {
    typealias Stamp = BackupSource.Stamp

    /// 写したものの記録
    struct Record: Codable, Equatable, Sendable {
        /// 写した時の、アプリの側と写しの側
        struct Copy: Codable, Equatable, Sendable {
            var source: Stamp
            var copy: Stamp
        }

        var copies: [String: Copy] = [:]
        /// アプリで消したもの。写しをゴミ箱に移したら外す。
        var deleted: Set<String> = []
    }

    struct Restored: Sendable {
        /// 戻したファイルの数
        var count = 0
        var failures = 0
        /// 中身を混ぜて戻すファイル
        var merged: [String: Data] = [:]
        /// 同じ議事録がアプリに別の名前であるため、要らなくなった写し
        var outdated: Set<String> = []
    }

    /// 「ファイル」や iCloud と順番にファイルを使う時の、待ち方。1 回の保存の間だけ使う。
    final class Turns: @unchecked Sendable {
        /// 相手の返事を待つ秒数
        let patience: Double
        /// 返事がなかったので、もう待たない
        fileprivate(set) var gaveUp = false

        init(patience: Double = 20) { self.patience = patience }
    }

    static let name = "授業議事録"
    static let trash = "ゴミ箱"
    /// ゴミ箱に残しておく日数
    static let trashDays = 30

    var source: BackupSource
    var folder: URL
    var turns = Turns()

    /// 前に作った写しか、そのために選んだフォルダか
    static func isBackup(_ folder: URL) -> Bool {
        folder.lastPathComponent == name || BackupSource.exists(folder.appending(path: BackupSource.minutes)) && BackupSource.exists(folder.appending(path: BackupSource.others))
    }

    private func url(_ path: String) -> URL { folder.appending(path: path) }

    // MARK: 戻す

    /// アプリにないファイルを写しから戻す。names のファイルは戻さずに中身を返す。
    /// deleted は、アプリで消したと分かっている議事録の id。
    /// bringsAudio が false なら、音声は、読めることだけを確かめる。
    func restore(
        merging names: Set<String>, deleted: Set<String>, record: Record, bringsAudio: Bool = true, progress: @Sendable (Double) -> Void = { _ in }
    ) -> Restored {
        let here = source.list(), there = BackupSource.list(url)
        let singles = Set(BackupSource.merged.map { "\(BackupSource.others)/\($0)" })
        let missing = there.keys.filter { here[$0] == nil && !singles.contains($0) && !record.deleted.contains($0) }
        // 日付や科目を変えた議事録は、名前の違うファイルでアプリに残っている
        var known = deleted
        if missing.contains(where: { $0.hasPrefix(BackupSource.minutes) }) {
            for path in here.keys where path.hasPrefix(BackupSource.minutes) {
                if let id = BackupFolder.minutesID(source.url(path)) { known.insert(id) }
            }
        }

        var result = Restored()
        // 授業の情報を先に戻す。途中で終わっても、音声だけの授業にはならない。
        let lessons = missing.filter { $0.hasSuffix("/lesson.json") }.sorted()
        let ordered = lessons + missing.filter { !$0.hasSuffix("/lesson.json") }.sorted()
        for (index, path) in ordered.enumerated() {
            progress(Double(index) / Double(ordered.count))
            do {
                if path.hasPrefix(BackupSource.minutes), let id = try reading(url(path), BackupFolder.minutesID), known.contains(id) {
                    result.outdated.insert(path)
                    continue
                }
                // 圧縮する前の録音は、圧縮したものがあれば要らない
                if let encoded = BackupFolder.encoded(path), here[encoded] != nil || there[encoded] != nil { continue }
                if !bringsAudio, path.hasSuffix(BackupSource.recording) || path.hasSuffix(BackupSource.encoded) {
                    guard try reading(url(path), BackupFolder.isReadable) else { throw CocoaError(.fileReadCorruptFile) }
                } else {
                    try bring(path)
                }
                result.count += 1
            } catch {
                result.failures += 1
            }
        }
        for name in names where there["\(BackupSource.others)/\(name)"] != nil {
            do {
                result.merged[name] = try reading(url("\(BackupSource.others)/\(name)")) { try Data(contentsOf: $0) }
            } catch {
                result.failures += 1
            }
        }
        return result
    }

    private func bring(_ path: String) throws {
        let target = source.url(path), parent = target.deletingLastPathComponent(), temporary = parent.appending(path: ".restoring")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try reading(url(path)) { try BackupFolder.copy($0, to: temporary) }
        // 戻している間にアプリが書いていたら、そちらを残す
        if BackupSource.exists(target) {
            try FileManager.default.removeItem(at: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: target)
        }
    }

    // MARK: 写す

    /// 変わったファイルを写し、アプリで消したものはゴミ箱に移す。seen には、アプリにあったファイルを足す。
    /// busy は録音中や圧縮中の授業のフォルダの名前。checksCopies なら、写しが今もそのままかどうかも確かめる。
    /// 一部のファイルで失敗しても残りは続け、最後に最初の失敗を投げる。
    func save(_ record: inout Record, seen: inout Set<String>, busy: Set<String> = [], checksCopies: Bool) throws {
        // フォルダごと消されていたら、前に写したという記録は当てにならない
        let checksCopies = checksCopies || !BackupSource.exists(url(BackupSource.minutes))
        for name in [BackupSource.minutes, BackupSource.recordings, "\(BackupSource.others)/AI"] {
            try FileManager.default.createDirectory(at: url(name), withIntermediateDirectories: true)
        }
        func isBusy(_ path: String) -> Bool {
            let parts = path.split(separator: "/")
            return parts[0] == BackupSource.recordings && busy.contains(String(parts[1]))
        }
        let bin = "\(BackupFolder.trash)/\(BackupFolder.timestamp())", here = source.list()
        seen.formUnion(here.keys)
        var failure: Error?
        for (path, stamp) in here.sorted(by: { $0.key < $1.key }) where !isBusy(path) {
            let old = record.copies[path]
            if let old, old.source == stamp, !checksCopies || BackupSource.stamp(of: url(path)) == old.copy { continue }
            do {
                record.copies[path] = try put(path, stamp, old: old?.copy, bin: bin) ?? old
            } catch {
                failure = failure ?? error
            }
        }
        // 写しがすべて揃うまでは、何も消さない
        if let failure { throw failure }
        for path in record.deleted.sorted() where here[path] == nil && !isBusy(path) {
            try discard(path, bin: bin)
            record.copies[path] = nil
            record.deleted.remove(path)
        }
        record.deleted.subtract(here.keys)
        emptyTrash()
    }

    /// 写したものの記録を返す。写さなかった時は nil。
    private func put(_ path: String, _ stamp: Stamp, old: Stamp?, bin: String) throws -> Record.Copy? {
        let file = source.url(path), target = url(path), there = BackupSource.stamp(of: target)
        if let there, BackupFolder.isSame(file, stamp, target, there) { return Record.Copy(source: stamp, copy: there) }
        // 壊れたファイルで、前の良い写しを置き換えない
        if there != nil, !BackupFolder.isReadable(file) { return nil }

        let parent = target.deletingLastPathComponent(), temporary = parent.appending(path: ".writing")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        do {
            try BackupFolder.copy(file, to: temporary)
        } catch {
            // 写している間に、アプリが名前を変えたか消した
            if !BackupSource.exists(file) { return nil }
            throw error
        }
        try writing(target) { target in
            if let there {
                // 自分で写したものだけを置き換える。違うものと音声は、ゴミ箱に残す。
                if there == old, !path.hasSuffix(BackupSource.recording), !path.hasSuffix(BackupSource.encoded) {
                    try FileManager.default.removeItem(at: target)
                } else if BackupSource.exists(target) {
                    try throwAway(target, path, bin: bin)
                }
            }
            try FileManager.default.moveItem(at: temporary, to: target)
        }
        return BackupSource.stamp(of: target).map { Record.Copy(source: stamp, copy: $0) }
    }

    private func discard(_ path: String, bin: String) throws {
        let target = url(path)
        guard BackupSource.stamp(of: target) != nil else { return }
        // 圧縮する前の録音は大きいので、圧縮したものがあれば残さない
        let isReplaced = BackupFolder.encoded(path).map { BackupSource.exists(url($0)) } ?? false
        try writing(target) { target in
            if isReplaced { try FileManager.default.removeItem(at: target) } else { try throwAway(target, path, bin: bin) }
        }
        let parent = target.deletingLastPathComponent()
        if path.hasPrefix(BackupSource.recordings), BackupSource.contents(parent).isEmpty { try? FileManager.default.removeItem(at: parent) }
    }

    private func throwAway(_ target: URL, _ path: String, bin: String) throws {
        let place = url("\(bin)/\(path)")
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: target, to: place)
    }

    func emptyTrash(on today: Day = Day()) {
        for name in BackupSource.contents(url(BackupFolder.trash)) {
            guard let day = Day(String(name.prefix(10))), day.days(until: today) > BackupFolder.trashDays else { continue }
            try? FileManager.default.removeItem(at: url("\(BackupFolder.trash)/\(name)"))
        }
    }

    // MARK: モデル

    /// 使える形に変えたモデルも置いておき、入れ直した時に取り直さなくて済むようにする。
    /// 1GB あるので、同じ iPad の中でファイルの中身を共有でき、容量が増えない時だけ写す。
    @discardableResult
    func saveModel(_ model: URL) -> Bool {
        guard clone(model, to: copy(of: model)) else { return false }
        // iPad 全体のバックアップの容量は使わない
        var folder = copy(of: model), values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return true
    }

    /// 写しがあれば戻す
    func restoreModel(to model: URL) -> Bool { clone(copy(of: model), to: model) }

    func dropModel(_ model: URL) { try? FileManager.default.removeItem(at: copy(of: model)) }

    private func copy(of model: URL) -> URL { url("モデル/\(model.lastPathComponent)") }

    private func clone(_ source: URL, to target: URL) -> Bool {
        guard !isInCloud else { return false }
        let files = BackupSource.contents(source)
        guard !files.isEmpty, !BackupSource.exists(target) else { return false }
        let temporary = target.deletingLastPathComponent().appending(path: ".copying")
        do {
            try? FileManager.default.removeItem(at: temporary)
            try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
            for name in files where clonefile(source.appending(path: name).path, temporary.appending(path: name).path, 0) != 0 { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.moveItem(at: temporary, to: target)
            return true
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            return false
        }
    }

    // MARK: ファイル

    private static func copy(_ file: URL, to temporary: URL) throws {
        if BackupSource.exists(temporary) { try FileManager.default.removeItem(at: temporary) }
        try FileManager.default.copyItem(at: file, to: temporary)
    }

    /// 音声は大きいので、大きさと日時だけで比べる。保存先によっては、日時の細かい所が落ちる。
    private static func isSame(_ file: URL, _ stamp: Stamp, _ copy: URL, _ other: Stamp) -> Bool {
        guard stamp.size == other.size, abs(stamp.modified.timeIntervalSince(other.modified)) < 2.5 else { return false }
        return stamp.size > 2_000_000 || FileManager.default.contentsEqual(atPath: file.path, andPath: copy.path)
    }

    static func isReadable(_ file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped), !data.isEmpty else { return false }
        switch file.pathExtension {
        case "md": return MarkdownFile.minutes(from: String(decoding: data, as: UTF8.self)) != nil
        case "json": return (try? JSONSerialization.jsonObject(with: data)) != nil
        default: return true
        }
    }

    private static func minutesID(_ file: URL) -> String? {
        (try? String(contentsOf: file, encoding: .utf8)).flatMap { MarkdownFile.minutes(from: $0)?.id }
    }

    /// 圧縮する前の録音なら、圧縮したものの場所
    private static func encoded(_ path: String) -> String? {
        path.hasSuffix(BackupSource.recording) ? String(path.dropLast(BackupSource.recording.count)) + BackupSource.encoded : nil
    }

    static func timestamp(_ date: Date = Date()) -> String {
        let parts = Day.calendar.dateComponents([.hour, .minute, .second], from: date)
        return "\(Day(date)) " + String(format: "%02d.%02d.%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    // MARK: 「ファイル」や iCloud と順番に使う

    private var isInCloud: Bool { (try? folder.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true }

    private func reading<T>(_ file: URL, _ work: (URL) throws -> T) throws -> T { try inTurn(file, writes: false, work) }
    private func writing(_ file: URL, _ work: (URL) throws -> Void) throws { try inTurn(file, writes: true, work) }

    /// 同じファイルを使っている相手が、順番を空けるのを待つ。相手が固まっていて返事がなければ、待つのをやめてそのまま使う。
    private func inTurn<T>(_ file: URL, writes: Bool, _ work: (URL) throws -> T) throws -> T {
        guard !turns.gaveUp else { return try work(file) }
        let coordinator = NSFileCoordinator()
        let limit = DispatchWorkItem { coordinator.cancel() }
        // iCloud から取り寄せる時だけは、時間がかかっても終わるまで待つ
        if writes || !isInCloud { DispatchQueue.global().asyncAfter(deadline: .now() + turns.patience, execute: limit) }
        var result: Result<T, Error>?, failure: NSError?
        if writes {
            coordinator.coordinate(writingItemAt: file, options: .forReplacing, error: &failure) { url in result = Result { try work(url) } }
        } else {
            coordinator.coordinate(readingItemAt: file, options: [], error: &failure) { url in result = Result { try work(url) } }
        }
        limit.cancel()
        if let result { return try result.get() }
        if let failure, failure.code != CocoaError.Code.userCancelled.rawValue { throw failure }
        turns.gaveUp = true
        return try work(file)
    }
}
