import CryptoKit
import Foundation
import MinutesEngine

/// GitHub の新しい版を、この iPad の Minutes.swiftpm に入れる。
/// 中身が変わったファイルだけを書き換えるので、Swift Playground は、変わった所だけを組み立て直す。
public enum AppUpdate {
    public enum Failure: LocalizedError {
        case notMinutes
        case broken

        public var errorDescription: String? {
            switch self {
            case .notMinutes: "Swift Playground で開いている Minutes.swiftpm を選んでください。"
            case .broken: "新しい版を受け取れませんでした。少し待ってから、もう一度押してください。"
            }
        }
    }

    /// GitHub にあるファイル。identifier は、git が中身から決めるもの。
    struct File: Equatable, Sendable {
        var path: String
        var identifier: String
    }

    private static let repository = "prak59459-create/jugyogijiroku"
    private static let folder = "Minutes.swiftpm/"

    /// 選んだ project を新しい版にして、変えたファイルの数を返す。progress には、受け取った割合が届く。
    public static func install(in project: URL, session: URLSession = .shared, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Int {
        let isScoped = project.startAccessingSecurityScopedResource()
        defer { if isScoped { project.stopAccessingSecurityScopedResource() } }
        guard isMinutes(project) else { throw Failure.notMinutes }
        let api: String = "https://api.github.com/repos/\(repository)/"
        let commit = String(decoding: try await data(api + "commits/main", accept: "application/vnd.github.sha", session), as: UTF8.self)
        let files: [File] = try list(try await data("\(api)git/trees/\(commit)?recursive=1", session))
        let changed: [File] = try await DispatchQueue.global(qos: .userInitiated).run { files.filter { !isSame($0, in: project) } }
        let place: String = "https://raw.githubusercontent.com/\(repository)/\(commit)/\(folder)"
        // 全部そろってから書くので、途中で通信が切れても、前の版のまま残る
        let contents = try await withThrowingTaskGroup(of: (path: String, data: Data).self) { group in
            for file in changed {
                group.addTask {
                    let received = try await data(place + file.path, session)
                    guard identifier(received) == file.identifier else { throw Failure.broken }
                    return (file.path, received)
                }
            }
            var contents: [String: Data] = [:]
            for try await item in group {
                contents[item.path] = item.data
                progress(Double(contents.count) / Double(changed.count))
            }
            return contents
        }
        return try await DispatchQueue.global(qos: .userInitiated).run { try write(contents, keeping: files, in: project) }
    }

    /// git が中身に付ける識別子
    public static func identifier(_ data: Data) -> String {
        var hash = Insecure.SHA1()
        hash.update(data: Data("blob \(data.count)\0".utf8))
        hash.update(data: data)
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// 間違えて、ほかのアプリを書き換えないように確かめる
    private static func isMinutes(_ project: URL) -> Bool {
        let settings: String = (try? String(contentsOf: project.appending(path: "Package.swift"), encoding: .utf8)) ?? ""
        return settings.contains("name: \"Minutes\"") && FileManager.default.fileExists(atPath: project.appending(path: "Sources").path)
    }

    private static func isSame(_ file: File, in project: URL) -> Bool {
        guard let data = try? Data(contentsOf: project.appending(path: file.path), options: .mappedIfSafe) else { return false }
        return identifier(data) == file.identifier
    }

    // MARK: GitHub から受け取る

    private struct Tree: Decodable {
        struct Entry: Decodable {
            var path: String
            var type: String
            var sha: String
        }

        var tree: [Entry]
        var truncated: Bool
    }

    private static func list(_ answer: Data) throws -> [File] {
        let tree = try JSONDecoder().decode(Tree.self, from: answer)
        var files: [File] = []
        for entry in tree.tree where entry.type == "blob" && entry.path.hasPrefix(folder) {
            files.append(File(path: String(entry.path.dropFirst(folder.count)), identifier: entry.sha))
        }
        // 一覧が途中で切れていると、いるファイルまで消してしまう
        guard !tree.truncated, files.contains(where: { $0.path == "Package.swift" }) else { throw Failure.broken }
        return files
    }

    private static func data(_ address: String, accept: String = "*/*", _ session: URLSession) async throws -> Data {
        guard let url = URL(string: address) else { throw Failure.broken }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.broken }
        return data
    }

    // MARK: 書き込む

    private static func write(_ contents: [String: Data], keeping files: [File], in project: URL) throws -> Int {
        let manager = FileManager.default
        var count = 0
        for (path, data) in contents {
            let place: URL = project.appending(path: path)
            let old: Data? = try? Data(contentsOf: place)
            let new: Data = path == "Package.swift" ? keepingSigning(data, from: old ?? Data()) : data
            if new == old { continue }
            try manager.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try new.write(to: place, options: .atomic)
            count += 1
        }
        // GitHub からなくなった Swift のファイルを残すと、同じものが 2 つあることになり、動かなくなる
        let known: Set<String> = Set(files.map(\.path))
        for folder in Set(known.filter { $0.contains("/") }.map { String($0.prefix { $0 != "/" }) }) {
            let names: [String] = manager.enumerator(atPath: project.appending(path: folder).path)?.compactMap { $0 as? String } ?? []
            for name in names where name.hasSuffix(".swift") && !known.contains("\(folder)/\(name)") {
                let place: URL = project.appending(path: "\(folder)/\(name)")
                // 「ファイル」の「最近削除した項目」に入れる。入れられない場所では、そのまま消す。
                if (try? manager.trashItem(at: place, resultingItemURL: nil)) == nil { try manager.removeItem(at: place) }
                count += 1
            }
        }
        return count
    }

    /// Swift Playground がこの iPad に合わせて書いた値（署名に使うもの）は、そのまま残す
    private static func keepingSigning(_ new: Data, from old: Data) -> Data {
        let mine: [String] = String(decoding: old, as: UTF8.self).components(separatedBy: "\n")
        var lines: [String] = String(decoding: new, as: UTF8.self).components(separatedBy: "\n")
        for key in ["bundleIdentifier:", "teamIdentifier:"] {
            guard let line = mine.first(where: { $0.contains(key) }), let index = lines.firstIndex(where: { $0.contains(key) }) else { continue }
            lines[index] = line
        }
        return Data(lines.joined(separator: "\n").utf8)
    }
}
