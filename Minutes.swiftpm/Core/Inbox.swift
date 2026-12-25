import Foundation
import UniformTypeIdentifiers

/// 保存先のフォルダの中の「取り込み」。ここに録音を入れておくと、アプリを開いた時に自動で取り込む。
public struct Inbox: Sendable {
    public static let name = "取り込み"

    public struct Item: Hashable, Identifiable, Sendable {
        public var name: String
        public var size: Int
        var modified: Date
        public var id: String { key }
        /// 同じファイルを 2 回取り込まないための目印
        public var key: String { "\(name)|\(size)|\(Int(modified.timeIntervalSince1970))" }
    }

    /// 保存先のフォルダ
    public var folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    private var place: URL { folder.appending(path: Inbox.name, directoryHint: .isDirectory) }
    public func url(_ item: Item) -> URL { place.appending(path: item.name) }

    /// 入っている録音と動画。まだ iCloud から届いていないものは、取り寄せるように頼み、次の時に数える。
    public func list() throws -> [Item] {
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        return BackupSource.contents(place).sorted().compactMap { name in
            guard Inbox.isRecording(name) else { return nil }
            let file = place.appending(path: name)
            guard let stamp = BackupSource.stamp(of: file) else { return nil }
            guard stamp.size >= 0 else {
                try? FileManager.default.startDownloadingUbiquitousItem(at: file)
                return nil
            }
            return stamp.size == 0 ? nil : Item(name: name, size: stamp.size, modified: stamp.modified)
        }
    }

    static func isRecording(_ name: String) -> Bool {
        let suffix = (name as NSString).pathExtension.lowercased()
        // ボイスメモの、重ねて録った録音
        if suffix == "qta" { return true }
        guard !suffix.isEmpty, let type = UTType(filenameExtension: suffix) else { return false }
        return type.conforms(to: .audio) || type.conforms(to: .movie)
    }

    /// 取り込んだ録音を、ゴミ箱に移す
    public func clear(_ item: Item) throws {
        let file = url(item)
        guard BackupSource.exists(file) else { return }
        let bin = folder.appending(path: "\(BackupFolder.trash)/\(BackupFolder.timestamp())/\(Inbox.name)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: file, to: bin.appending(path: item.name))
    }
}
