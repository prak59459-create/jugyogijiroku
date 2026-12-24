import Foundation
import Testing
@testable import MinutesCore

/// 決めた長さで接続が切れる、にせの配信元
private final class FlakyServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var file = Data()
    /// 受け取った分が書かれるファイル
    nonisolated(unsafe) static var partial = URL.temporaryDirectory
    /// 1 回の接続で送る長さ
    nonisolated(unsafe) static var limit = Int.max
    nonisolated(unsafe) static var resumes = true
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var requests: [String?] = []

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FlakyServer.self]
        return configuration
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let server = FlakyServer.self
        let range = request.value(forHTTPHeaderField: "Range")
        server.requests.append(range)
        let start = server.resumes ? range.flatMap { Int($0.dropFirst(6).dropLast()) } ?? 0 : 0
        let status = server.status == 200 && start > 0 ? 206 : server.status
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        let rest = server.file[start...]
        client?.urlProtocol(self, didLoad: Data(rest.prefix(server.limit)))
        if rest.count > server.limit {
            // 送った分が書き込まれてから切る
            let deadline = Date().addingTimeInterval(120)
            while ResumableDownload.size(of: server.partial) < start + server.limit, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

@Suite(.serialized) struct DownloadTests {
    private let folder: TemporaryFolder
    private let source = URL(string: "https://example.com/model.gguf")!
    private var destination: URL { folder.url.appending(path: "model.gguf") }

    init() throws {
        folder = try TemporaryFolder()
        FlakyServer.file = Data((0..<100_000).map { UInt8(truncatingIfNeeded: $0 * 7) })
        FlakyServer.partial = ResumableDownload.partial(of: destination)
        FlakyServer.limit = .max
        FlakyServer.resumes = true
        FlakyServer.status = 200
        FlakyServer.requests = []
    }

    private func download() async throws {
        try await ResumableDownload.run(from: source, to: destination, bytes: Int64(FlakyServer.file.count), configuration: FlakyServer.configuration) { _ in }
    }

    @Test func continuesAfterDisconnect() async throws {
        FlakyServer.limit = 40_000
        try await download()
        #expect(try Data(contentsOf: destination) == FlakyServer.file)
        #expect(FlakyServer.requests == [nil, "bytes=40000-", "bytes=80000-"])
        #expect(!FileManager.default.fileExists(atPath: ResumableDownload.partial(of: destination).path))
    }

    /// 続きから送れない配信元なら、最初から取る
    @Test func restartsWhenServerCannotResume() async throws {
        try Data(count: 30_000).write(to: ResumableDownload.partial(of: destination))
        FlakyServer.resumes = false
        try await download()
        #expect(try Data(contentsOf: destination) == FlakyServer.file)
        #expect(FlakyServer.requests == ["bytes=30000-"])
    }

    /// Wi-Fi のログイン画面などが届いた時は、続きに混ぜない
    @Test func refusesOtherContent() async throws {
        let bytes = Int64(FlakyServer.file.count)
        FlakyServer.file = Data("<html></html>".utf8)
        await #expect(throws: URLError.self) {
            try await ResumableDownload.run(from: source, to: destination, bytes: bytes, configuration: FlakyServer.configuration) { _ in }
        }
        #expect(FlakyServer.requests.count == 1)
        #expect(ResumableDownload.size(of: ResumableDownload.partial(of: destination)) == 0)
    }

    @Test func givesUpWhenMissing() async throws {
        FlakyServer.status = 404
        await #expect(throws: URLError.self) { try await download() }
        #expect(FlakyServer.requests.count == 1)
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }
}
