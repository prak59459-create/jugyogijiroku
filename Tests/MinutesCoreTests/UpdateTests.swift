import Foundation
import Testing
@testable import MinutesCore

/// 決めたファイルが置いてある、にせの GitHub
private final class FakeGitHub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var answers: [String: Data] = [:]
    nonisolated(unsafe) static var requests = Log<String>()

    /// broken のファイルだけは、一覧と違う中身を返す
    static func session(_ files: [String: String], broken: String? = nil, truncated: Bool = false) throws -> URLSession {
        let entries: [[String: String]] = files.map { path, text in
            ["path": "Minutes.swiftpm/\(path)", "type": "blob", "sha": AppUpdate.identifier(Data(text.utf8))]
        }
        let others = [["path": "README.md", "type": "blob", "sha": "0"], ["path": "Minutes.swiftpm/Sources", "type": "tree", "sha": "1"]]
        let api = "https://api.github.com/repos/prak59459-create/jugyogijiroku/"
        answers = [
            api + "commits/main": Data("abc123".utf8),
            api + "git/trees/abc123?recursive=1": try JSONSerialization.data(withJSONObject: ["tree": entries + others, "truncated": truncated]),
        ]
        for (path, text) in files {
            answers["https://raw.githubusercontent.com/prak59459-create/jugyogijiroku/abc123/Minutes.swiftpm/\(path)"] = Data((path == broken ? "壊れた" : text).utf8)
        }
        requests = Log<String>()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeGitHub.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let address = request.url!.absoluteString
        FakeGitHub.requests.add(address)
        let answer = FakeGitHub.answers[address]
        let response = HTTPURLResponse(url: request.url!, statusCode: answer == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: answer ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// にせの GitHub は 1 つしかないので、順に動かす
@Suite(.serialized) struct AppUpdateTests {
    private func settings(name: String = "Minutes", team: String, version: String) -> String {
        "let package = Package(\n    name: \"\(name)\",\n    teamIdentifier: \"\(team)\",\n    displayVersion: \"\(version)\",\n)\n"
    }

    /// Swift Playground で開いている、前の版
    private func oldVersion(in folder: TemporaryFolder, name: String = "Minutes") throws -> URL {
        let project = folder.url.appending(path: "Minutes.swiftpm")
        let files = [
            "Package.swift": settings(name: name, team: "MYTEAM", version: "1.0"), "Sources/Same.swift": "let same = 1\n",
            "Core/Deep/Changed.swift": "let old = 1\n", "Core/Deep/Stale.swift": "let stale = 1\n", "Sources/Stale.swift": "let stale = 1\n",
            "Sources/メモ.txt": "自分のメモ",
        ]
        for (path, text) in files {
            let place = project.appending(path: path)
            try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: place)
        }
        return project
    }

    private func text(_ path: String, in project: URL) -> String? {
        try? String(contentsOf: project.appending(path: path), encoding: .utf8)
    }

    private var newFiles: [String: String] {
        [
            "Package.swift": settings(team: "", version: "1.1"), "Sources/Same.swift": "let same = 1\n",
            "Core/Deep/Changed.swift": "let new = 2\n", "Notebook/Added.swift": "let added = 3\n",
        ]
    }

    /// `git hash-object` と同じになる
    @Test func namesFilesLikeGit() {
        #expect(AppUpdate.identifier(Data("hello\n".utf8)) == "ce013625030ba8dba906f756967f9e9ca394464a")
        #expect(AppUpdate.identifier(Data()) == "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391")
    }

    /// 変わったファイルだけを受け取って書く。署名に使う値と、同じ中身のファイルには触らない。
    @Test func replacesOnlyChangedFiles() async throws {
        let folder = try TemporaryFolder(), project = try oldVersion(in: folder)
        let old = Date(timeIntervalSince1970: 1_000_000)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: project.appending(path: "Sources/Same.swift").path)
        let session = try FakeGitHub.session(newFiles), shares = Log<Double>()
        let count = try await AppUpdate.install(in: project, session: session) { shares.add($0) }
        #expect(count == 5 && shares.values.last == 1)
        #expect(text("Package.swift", in: project) == settings(team: "MYTEAM", version: "1.1"))
        #expect(text("Core/Deep/Changed.swift", in: project) == "let new = 2\n")
        #expect(text("Notebook/Added.swift", in: project) == "let added = 3\n")
        #expect(text("Core/Deep/Stale.swift", in: project) == nil && text("Sources/Stale.swift", in: project) == nil)
        #expect(text("Sources/メモ.txt", in: project) == "自分のメモ")
        let date = try FileManager.default.attributesOfItem(atPath: project.appending(path: "Sources/Same.swift").path)[.modificationDate] as? Date
        #expect(date == old && !FakeGitHub.requests.values.contains { $0.hasSuffix("Same.swift") })

        // もう一度しても、何も変わらない
        let again = try await AppUpdate.install(in: project, session: session)
        #expect(again == 0)
        withExtendedLifetime(folder) {}
    }

    /// 受け取ったものがおかしい時や、ほかのアプリを選んだ時は、何も変えない
    @Test func changesNothingWhenSomethingIsWrong() async throws {
        let folder = try TemporaryFolder(), project = try oldVersion(in: folder)
        let broken = try FakeGitHub.session(newFiles, broken: "Notebook/Added.swift")
        await #expect(throws: AppUpdate.Failure.broken) { _ = try await AppUpdate.install(in: project, session: broken) }
        let cut = try FakeGitHub.session(newFiles, truncated: true)
        await #expect(throws: AppUpdate.Failure.broken) { _ = try await AppUpdate.install(in: project, session: cut) }
        #expect(text("Core/Deep/Changed.swift", in: project) == "let old = 1\n" && text("Core/Deep/Stale.swift", in: project) != nil)

        let other = try TemporaryFolder(), otherProject = try oldVersion(in: other, name: "LocalLLM")
        let session = try FakeGitHub.session(newFiles)
        await #expect(throws: AppUpdate.Failure.notMinutes) { _ = try await AppUpdate.install(in: otherProject, session: session) }
        #expect(text("Core/Deep/Changed.swift", in: otherProject) == "let old = 1\n")
        withExtendedLifetime((folder, other)) {}
    }
}
