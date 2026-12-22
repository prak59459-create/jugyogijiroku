import Foundation
import Testing
@testable import MinutesCore

@Suite struct SyncAddressTests {
    @Test func acceptsUsualInput() {
        #expect(SyncClient.address(" minutes.example.workers.dev/mcp ")?.absoluteString == "https://minutes.example.workers.dev")
        #expect(SyncClient.address("https://a.example/")?.absoluteString == "https://a.example")
        #expect(SyncClient.address("http://a.example") == nil)
        #expect(SyncClient.address("http://127.0.0.1:8799")?.absoluteString == "http://127.0.0.1:8799")
        #expect(SyncClient.address("") == nil)
    }
}

/// server/ を実際に動かして、2台の端末として同期する。MINUTES_SERVER がある時だけ行う。
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["MINUTES_SERVER"] != nil))
struct SyncTests {
    private struct Device {
        let folder: TemporaryFolder
        let library: Library
        let client: SyncClient

        @MainActor init() async throws {
            folder = try TemporaryFolder()
            library = try Library(documents: folder.url.appending(path: "Documents"), data: folder.url.appending(path: "Data"))
            let environment = ProcessInfo.processInfo.environment
            let url = try #require(SyncClient.address(environment["MINUTES_SERVER"] ?? ""))
            let pairing = try await SyncClient.pair(url, password: environment["MINUTES_PASSWORD"] ?? "", name: "試験")
            client = SyncClient(baseURL: url, token: pairing.token)
        }

        @MainActor func sync() async throws { try await SyncEngine(library: library, api: client).run() }
    }

    private func minutes(_ body: String, title: String = "題名") -> Minutes {
        Minutes(date: day("2027-04-12"), period: 2, subject: "理科", title: title, body: body)
    }

    @Test func sendsMaskedTextAndRestoresNames() async throws {
        let a = try await Device(), b = try await Device()
        let item = minutes("## 要点\n\n- 田中さんの質問\n\n## 宿題\n\n- [ ] ワーク（期限: 2027-04-19）")
        try a.library.save(item)
        try await a.sync()
        #expect(a.library.dirtyItems.isEmpty)

        // もう1台は名前を知らないので、伏せたまま届く
        try await b.sync()
        #expect(b.library.minutes[item.id]?.body.contains("［名前1］さんの質問") == true)
        #expect(b.library.homework.values.contains { $0.minutesId == item.id && $0.due == day("2027-04-19") })

        // 書き足して返すと、元の端末では名前が戻る
        var edited = try #require(b.library.minutes[item.id])
        edited.body += "\n\n## まとめ\n\n- ［名前1］さんに答えた"
        try b.library.save(edited)
        try await b.sync()
        try await a.sync()
        #expect(a.library.minutes[item.id]?.body.contains("- 田中さんに答えた") == true)
        #expect(a.library.aiLines(item.id)?.contains("- 田中さんに答えた") == true)
        #expect(a.library.dirtyItems.isEmpty)
    }

    @Test func keepsBothVersionsOnConflict() async throws {
        let a = try await Device(), b = try await Device()
        let item = minutes("最初")
        try a.library.save(item)
        try await a.sync()
        try await b.sync()

        var fromA = item, fromB = try #require(b.library.minutes[item.id])
        fromA.body = "A の版"
        fromB.body = "B の版"
        try b.library.save(fromB)
        try await b.sync()
        try a.library.save(fromA)
        try await a.sync()

        #expect(a.library.minutes[item.id]?.body == "B の版")
        let copy = try #require(a.library.minutes.values.first { $0.conflictOf == item.id })
        #expect(copy.body == "A の版")
        try await b.sync()
        #expect(b.library.minutes[copy.id]?.body == "A の版")
        #expect(a.library.dirtyItems.isEmpty && b.library.dirtyItems.isEmpty)
    }

    @Test func sendsDeletes() async throws {
        let a = try await Device(), b = try await Device()
        let item = minutes("消す")
        try a.library.save(item)
        try await a.sync()
        try await b.sync()
        try b.library.delete(.minutes, id: item.id)
        try await b.sync()
        try await a.sync()
        #expect(a.library.minutes[item.id] == nil)
        #expect(a.library.sync.minutes[item.id] == nil && b.library.sync.minutes[item.id] == nil)
    }

    /// 消している間に別の端末が編集したら、編集した方を残す
    @Test func editWinsOverDelete() async throws {
        let a = try await Device(), b = try await Device()
        let item = minutes("最初")
        try a.library.save(item)
        try await a.sync()
        try await b.sync()
        var edited = item
        edited.body = "編集した"
        try a.library.save(edited)
        try await a.sync()
        try b.library.delete(.minutes, id: item.id)
        try await b.sync()
        #expect(b.library.minutes[item.id]?.body == "編集した")
    }

    @Test func continuesAfterRefusedRecord() async throws {
        let a = try await Device()
        let long = minutes("", title: String(repeating: "長", count: 300)), good = minutes("送れる")
        try a.library.save(long)
        try a.library.save(good)
        await #expect(throws: SyncError.self) { try await a.sync() }
        #expect(a.library.dirtyItems.map(\.id) == [long.id])
        #expect(a.library.sync.minutes[good.id]?.version == 1)
    }

    @Test func readsManyPages() async throws {
        let a = try await Device(), b = try await Device()
        let items = (0..<45).map { minutes("\($0)") }
        for item in items { try a.library.save(item) }
        try await a.sync()
        try await b.sync()
        #expect(items.allSatisfy { b.library.minutes[$0.id] == $0 })
        let cursor = b.library.sync.cursor
        try await b.sync()
        #expect(b.library.sync.cursor == cursor)
    }

    @Test func explainsLoginFailures() async throws {
        let url = try #require(SyncClient.address(ProcessInfo.processInfo.environment["MINUTES_SERVER"] ?? ""))
        await #expect(throws: SyncError.wrongPassword) { _ = try await SyncClient.pair(url, password: "違うパスワード", name: "試験") }
        await #expect(throws: SyncError.unauthorized) { _ = try await SyncClient(baseURL: url, token: "x").changes(since: 0) }
        let device = try await Device()
        #expect(try await device.client.grants().isEmpty)
    }
}

/// AI の削除依頼。サーバーの代わりに決まった返事をする。
@MainActor @Suite struct DeleteRequestTests {
    private struct Server: SyncAPI {
        var page: ChangePage
        var accepts = true
        func changes(since cursor: Int) async throws -> ChangePage {
            cursor < page.cursor ? page : ChangePage(changes: [], cursor: cursor, hasMore: false)
        }
        func save<T: Encodable & Sendable>(_ kind: RecordKind, id: String, baseVersion: Int, data: T) async throws -> SaveResult {
            SaveResult(id: id, version: baseVersion + 1, conflict: false)
        }
        func delete(_ kind: RecordKind, id: String, baseVersion: Int) async throws -> Bool { true }
        func decideDelete(_ kind: RecordKind, id: String, approve: Bool, baseVersion: Int) async throws -> Bool { accepts }
    }

    private func page() throws -> ChangePage {
        try JSONDecoder().decode(ChangePage.self, from: Data(#"""
            {"changes":[{"id":"m1","kind":"minutes","version":4,"seq":9,"deleteRequested":true,"deleted":false,
            "data":{"date":"2027-04-12","subject":"理科","title":"光","body":"本文"}}],"cursor":9,"hasMore":false}
            """#.utf8))
    }

    @Test(arguments: [true, false]) func followsTheAnswer(approve: Bool) async throws {
        let folder = try TemporaryFolder()
        let library = try Library(documents: folder.url, data: folder.url.appending(path: "Data"))
        let engine = SyncEngine(library: library, api: Server(page: try page()))
        try await engine.run()
        #expect(library.minutes["m1"]?.period == nil && library.sync.minutes["m1"]?.deleteRequested == true)
        try await engine.decideDelete(.minutes, id: "m1", approve: approve)
        #expect((library.minutes["m1"] == nil) == approve)
        #expect(library.sync.minutes["m1"]?.deleteRequested != true)
    }
}
