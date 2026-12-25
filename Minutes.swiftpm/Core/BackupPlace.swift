import Foundation

/// 利用者が選んだ保存先。アプリを閉じても開けるように、ブックマークで覚えておく。
public struct BackupPlace: Codable, Equatable, Sendable {
    public enum Failure: Guided {
        case lost
        case inApp

        public var errorDescription: String? {
            switch self {
            case .lost: "保存先のフォルダが見つかりません。もう一度選んでください。"
            case .inApp: "そのフォルダは、ほかのアプリを消すと一緒に消えます。「このiPad内」か「iCloud Drive」を選んでください。"
            }
        }

        public var step: NextStep? { .folder }
    }

    /// 選んだフォルダ
    private var bookmark: Data
    /// 選んだフォルダの中に作ったフォルダの名前。選んだものが前の写しなら、そのまま使うので nil。
    private var subfolder: String?
    /// 画面に出す場所の名前
    public private(set) var label: String

    public init(picked: URL) throws {
        // 「このiPad内」には、アプリごとのフォルダも並んでいる
        guard !picked.path.contains("/Containers/Data/Application/") else { throw Failure.inApp }
        let isScoped = picked.startAccessingSecurityScopedResource()
        defer { if isScoped { picked.stopAccessingSecurityScopedResource() } }
        subfolder = BackupFolder.isBackup(picked) ? nil : BackupFolder.name
        let folder = subfolder.map { picked.appending(path: $0, directoryHint: .isDirectory) } ?? picked
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        bookmark = try BackupPlace.bookmark(picked)
        label = BackupPlace.label(folder)
    }

    /// 写しのフォルダを使えるようにして work を行う。フォルダを移したり名前を変えたりしても見つかる。
    public mutating func use<T>(_ work: (URL) throws -> T) throws -> T {
        var isStale = false
        guard let picked = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale) else { throw Failure.lost }
        let isScoped = picked.startAccessingSecurityScopedResource()
        defer { if isScoped { picked.stopAccessingSecurityScopedResource() } }
        // 「ファイル」で消したものは、しばらくゴミ箱に残っている
        guard BackupSource.exists(picked), !picked.pathComponents.contains(".Trash") else { throw Failure.lost }
        if isStale, let fresh = try? BackupPlace.bookmark(picked) { bookmark = fresh }
        let folder = subfolder.map { picked.appending(path: $0, directoryHint: .isDirectory) } ?? picked
        label = BackupPlace.label(folder)
        return try work(folder)
    }

    private static func bookmark(_ folder: URL) throws -> Data {
        try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private static func label(_ folder: URL) -> String {
        let parts = folder.standardizedFileURL.pathComponents
        for (mark, name) in [("File Provider Storage", "このiPad内"), ("com~apple~CloudDocs", "iCloud Drive")] {
            if let index = parts.lastIndex(of: mark) { return ([name] + parts[(index + 1)...]).joined(separator: " › ") }
        }
        return parts.suffix(2).joined(separator: " › ")
    }
}
