import AVFoundation
import CoreMedia
import Foundation

/// ボイスメモなど、ほかのアプリで録った音声。どの授業かを確かめてから保存する。
public struct ImportedRecording: Identifiable, Sendable {
    public enum Failure: LocalizedError {
        case unreadable

        public var errorDescription: String? { "音声として読めません。" }
    }

    public let id = UUID()
    /// 元のファイルの名前
    public var name: String
    /// 一時的に置いた音声 (m4a)
    public var audio: URL
    public var startedAt: Date
    public var seconds: Double
    public var period: Int?
    /// 分からない時は空
    public var subject = ""
    /// 「取り込み」のフォルダにあった時の、元のファイル
    public var item: Inbox.Item?
    /// 同じ時間の授業がある時に、その録音と合わせる
    public var joins = false

    /// 一時的な場所に写したファイル
    public struct Copy: Sendable {
        /// 元のファイルの名前（拡張子なし）
        public var name: String
        public var file: URL
        /// 元のファイルの日時
        public var savedAt: Date

        public var folder: URL { file.deletingLastPathComponent() }
    }

    /// 選ばれたファイルを写し取り、m4a でなければ変換する。iCloud にあれば、取り寄せるのを待つ。
    public static func read(_ file: URL) async throws -> ImportedRecording {
        try await read(DispatchQueue.global(qos: .userInitiated).run { try copy(file) })
    }

    public static func copy(_ file: URL) throws -> Copy {
        let folder = URL.temporaryDirectory.appending(path: "import-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let copy = folder.appending(path: "original").appendingPathExtension(file.pathExtension)
            let saved = try copyItem(file, to: copy)
            return Copy(name: file.deletingPathExtension().lastPathComponent, file: copy, savedAt: saved)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    public static func read(_ copy: Copy) async throws -> ImportedRecording {
        let file = copy.file
        do {
            let asset = AVURLAsset(url: file)
            guard let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty else { throw Failure.unreadable }
            let seconds = try await asset.load(.duration).seconds
            guard seconds.isFinite, seconds > 0 else { throw Failure.unreadable }
            let recordedAt = MediaDate.created(file) ?? copy.savedAt

            var audio = file
            if file.pathExtension.lowercased() != "m4a" {
                audio = copy.folder.appending(path: "audio.m4a")
                guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw Failure.unreadable }
                try await export.export(to: audio, as: .m4a)
                try FileManager.default.removeItem(at: file)
            }
            return ImportedRecording(name: copy.name, audio: audio, startedAt: recordedAt, seconds: seconds)
        } catch {
            try? FileManager.default.removeItem(at: copy.folder)
            throw error
        }
    }

    /// 一時的に置いた音声を消す
    public func discard() {
        try? FileManager.default.removeItem(at: audio.deletingLastPathComponent())
    }

    /// ほかのアプリや iCloud のファイルを写し、元のファイルの日時を返す
    private static func copyItem(_ file: URL, to destination: URL) throws -> Date {
        let isScoped = file.startAccessingSecurityScopedResource()
        defer { if isScoped { file.stopAccessingSecurityScopedResource() } }
        let turn = FileTurn(file, writes: false)
        defer { turn.finish() }
        // iCloud から取り寄せる時は、終わるまで待つ。ほかのアプリが固まっていて順番が来ない時は、そのまま写す。
        let place = try turn.wait(file.isInCloud ? nil : 20) ?? file
        try FileManager.default.copyItem(at: place, to: destination)
        return try place.resourceValues(forKeys: [.creationDateKey]).creationDate ?? Date()
    }
}

/// MP4 や QuickTime の見出し (moov の中の mvhd) に書かれた、録音した日時。
/// ファイルの日付は、共有や保存をすると変わってしまう。
enum MediaDate {
    static func created(_ file: URL, now: Date = Date()) -> Date? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(),
              let movie = box("moov", in: 0..<size, of: handle), let header = box("mvhd", in: movie, of: handle),
              let version = number(at: header.lowerBound, bytes: 1, of: handle),
              // 1904年からの秒数
              let seconds = number(at: header.lowerBound + 4, bytes: version == 1 ? 8 : 4, of: handle) else { return nil }
        let date = Date(timeIntervalSince1970: Double(seconds) - 2_082_844_800)
        // 書かれていないファイルは 1904 年などになる
        return date > Date(timeIntervalSince1970: 1_262_304_000) && date < now.addingTimeInterval(86_400) ? date : nil
    }

    /// 名前の付いた区画の中身の位置
    private static func box(_ name: String, in range: Range<UInt64>, of handle: FileHandle) -> Range<UInt64>? {
        var start = range.lowerBound
        while start + 8 <= range.upperBound {
            guard var size = number(at: start, bytes: 4, of: handle), let type = data(at: start + 4, bytes: 4, of: handle) else { return nil }
            var header: UInt64 = 8
            if size == 1 {
                guard let large = number(at: start + 8, bytes: 8, of: handle) else { return nil }
                size = large
                header = 16
            } else if size == 0 {
                size = range.upperBound - start
            }
            guard size >= header, size <= range.upperBound - start else { return nil }
            if type == Data(name.utf8) { return start + header..<start + size }
            start += size
        }
        return nil
    }

    private static func data(at offset: UInt64, bytes: Int, of handle: FileHandle) -> Data? {
        guard (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.read(upToCount: bytes), data.count == bytes else { return nil }
        return data
    }

    private static func number(at offset: UInt64, bytes: Int, of handle: FileHandle) -> UInt64? {
        data(at: offset, bytes: bytes, of: handle)?.reduce(0) { $0 << 8 | UInt64($1) }
    }
}
