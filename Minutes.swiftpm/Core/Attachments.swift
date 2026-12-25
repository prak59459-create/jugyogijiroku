import Foundation
import ImageIO
import MinutesEngine
import Observation

/// 授業に付けた、板書やプリントの写真、PDF、手書き
public struct Attachment: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case photo, pdf, drawing
    }

    public var id = UUID().uuidString.lowercased()
    public var kind: Kind
    public var file = ""
    /// 録音の始まりからの秒。分からなければ nil。
    public var time: Double?
    /// 写真や PDF から読み取った文字、手書きを文字にしたもの
    public var text = ""
    public var title = ""
    /// 手書きをした時の、ページの幅
    public var width: Double?
}

/// 授業ごとの付けたもの。Attachments/授業の id/ に、ファイルと index.json を置く。
@MainActor @Observable
public final class AttachmentStore {
    public private(set) var items: [String: [Attachment]] = [:]
    @ObservationIgnored public var onChange: () -> Void = {}
    @ObservationIgnored public let root: URL

    public init(data: URL) {
        root = data.appending(path: "Attachments", directoryHint: .isDirectory)
        load()
    }

    /// 保存先から戻した後にも読み直す
    public func load() {
        var found: [String: [Attachment]] = [:]
        for id in (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] {
            if let list = JSONFile.readOrSetAside([Attachment].self, at: index(id)).value, !list.isEmpty { found[id] = list }
        }
        items = found
    }

    public func folder(_ id: String) -> URL { root.appending(path: id, directoryHint: .isDirectory) }

    public func url(_ item: Attachment, in id: String) -> URL { folder(id).appending(path: item.file) }

    private func index(_ id: String) -> URL { folder(id).appending(path: "index.json") }

    @discardableResult
    public func add(_ data: Data, kind: Attachment.Kind, extension name: String, to id: String, time: Double?, title: String = "") throws -> Attachment {
        try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
        var item = Attachment(kind: kind, time: time, title: title)
        item.file = "\(item.id).\(name)"
        try data.write(to: url(item, in: id), options: .atomic)
        try save((items[id] ?? []) + [item], for: id)
        return item
    }

    public func update(_ item: Attachment, in id: String) throws {
        var list = items[id] ?? []
        guard let index = list.firstIndex(where: { $0.id == item.id }) else { return }
        list[index] = item
        try save(list, for: id)
    }

    public func remove(_ item: Attachment, from id: String) throws {
        try? FileManager.default.removeItem(at: url(item, in: id))
        try save((items[id] ?? []).filter { $0.id != item.id }, for: id)
    }

    /// 授業を消した時
    public func removeAll(_ id: String) {
        try? FileManager.default.removeItem(at: folder(id))
        if items.removeValue(forKey: id) != nil { onChange() }
    }

    /// ほかの iPad から受け取ったものを、読み取った文字や時刻ごと入れる
    @discardableResult
    public func adopt(_ item: Attachment, data: Data, to id: String) throws -> Attachment {
        try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
        var copy = item
        copy.id = UUID().uuidString.lowercased()
        let suffix = (item.file as NSString).pathExtension
        copy.file = suffix.isEmpty ? copy.id : "\(copy.id).\(suffix)"
        try data.write(to: url(copy, in: id), options: .atomic)
        try save((items[id] ?? []) + [copy], for: id)
        return copy
    }

    /// 手書き。1 つの授業に 1 つ。
    public func drawing(for id: String) -> Attachment? { items[id]?.first { $0.kind == .drawing } }

    public func saveDrawing(_ data: Data, width: Double, for id: String) throws -> Attachment {
        if var item = drawing(for: id) {
            try data.write(to: url(item, in: id), options: .atomic)
            item.width = width
            try update(item, in: id)
            return item
        }
        var item = try add(data, kind: .drawing, extension: "drawing", to: id, time: nil, title: "手書き")
        item.width = width
        try update(item, in: id)
        return item
    }

    /// 議事録を書く時に AI に見せる、写真と PDF と手書きの文字
    public func boardLines(_ id: String) -> [String] { AttachmentText.lines(items[id] ?? []) }

    private func save(_ list: [Attachment], for id: String) throws {
        try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
        try JSONFile.write(list, to: index(id))
        items[id] = list.isEmpty ? nil : list
        onChange()
    }
}

public enum AttachmentText {
    public static func label(_ kind: Attachment.Kind) -> String {
        switch kind {
        case .photo: "板書"
        case .pdf: "プリント"
        case .drawing: "手書きのメモ"
        }
    }

    /// 議事録を書く時に見せる文。時刻の順に。長すぎる時は切る。
    public static func lines(_ items: [Attachment], limit: Int = 4000) -> [String] {
        var lines: [String] = [], total = 0
        for item in items.sorted(by: { ($0.time ?? .infinity) < ($1.time ?? .infinity) }) {
            let text = item.text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
            let rest = limit - total
            guard !text.isEmpty else { continue }
            guard rest > 40 else { break }
            let time = item.time.map { "[\(Clock.text($0))] " } ?? ""
            let title = item.title.isEmpty || item.kind == .drawing ? "" : "「\(item.title)」"
            let line = "- \(time)\(label(item.kind))\(title): \(String(text.prefix(rest)))"
            lines.append(line)
            total += line.count
        }
        return lines
    }

    /// 探すための文
    public static func searchable(_ items: [Attachment]) -> String { items.map { $0.title + "\n" + $0.text }.joined(separator: "\n") }

    /// 文字起こしの中で、写真を出す所。撮った時刻の前で、いちばん近い発言の後に出す。
    public static func place(_ items: [Attachment], after utterances: [Utterance]) -> [UUID: [Attachment]] {
        guard let first = utterances.first else { return [:] }
        var placed: [UUID: [Attachment]] = [:]
        for item in items.sorted(by: { ($0.time ?? 0) < ($1.time ?? 0) }) where item.kind == .photo {
            guard let time = item.time else { continue }
            let before = utterances.last { $0.start <= time } ?? first
            placed[before.id, default: []].append(item)
        }
        return placed
    }
}

/// 写真を撮った日時（Exif）
public enum PhotoDate {
    private static let format: String = "yyyy:MM:dd HH:mm:ss"

    public static func taken(_ data: Data) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = format
        return formatter.date(from: text)
    }

    /// 録音の中の時刻。録音の間に撮ったものでなければ nil。
    public static func time(of date: Date, start: Date, duration: Double) -> Double? {
        let seconds = date.timeIntervalSince(start)
        return seconds >= -60 && seconds <= duration + 600 ? min(max(0, seconds), max(duration, 0)) : nil
    }
}

extension MinutesText {
    /// 表を Markdown にする。最初の行が見出し。
    public static func table(_ rows: [[String]]) -> String {
        guard let head = rows.first, !head.isEmpty else { return "" }
        func line(_ cells: [String]) -> String {
            let padded = (0..<head.count).map { index in index < cells.count ? cells[index] : "" }
            return "| " + padded.map { $0.replacingOccurrences(of: "|", with: "／").replacingOccurrences(of: "\n", with: " ") }.joined(separator: " | ") + " |"
        }
        let rule = "| " + Array(repeating: "---", count: head.count).joined(separator: " | ") + " |"
        return ([line(head), rule] + rows.dropFirst().map(line)).joined(separator: "\n")
    }
}
