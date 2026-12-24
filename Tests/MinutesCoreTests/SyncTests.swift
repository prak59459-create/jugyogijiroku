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

/// AI が MCP で直した議事録を、元に戻すか、そのまま使う
@MainActor @Suite struct AIRevisionTests {
    private struct Server: SyncAPI {
        var page: ChangePage
        func changes(since cursor: Int) async throws -> ChangePage {
            cursor < page.cursor ? page : ChangePage(changes: [], cursor: cursor, hasMore: false)
        }
        func save<T: Encodable & Sendable>(_ kind: RecordKind, id: String, baseVersion: Int, data: T) async throws -> SaveResult {
            SaveResult(id: id, version: baseVersion + 1, conflict: false)
        }
        func delete(_ kind: RecordKind, id: String, baseVersion: Int) async throws -> Bool { true }
        func decideDelete(_ kind: RecordKind, id: String, approve: Bool, baseVersion: Int) async throws -> Bool { true }
    }

    /// サーバーから届く 1 件。byAI が nil なら、古いサーバーと同じく書かない。
    private func receive(_ library: Library, seq: Int, version: Int, body: String, byAI: Bool?) async throws {
        var change: [String: Any] = [
            "id": "m1", "kind": "minutes", "version": version, "seq": seq, "deleteRequested": false, "deleted": false,
            "data": ["date": "2027-04-12", "subject": "理科", "title": "光", "body": body],
        ]
        if let byAI { change["byAI"] = byAI }
        let json = try JSONSerialization.data(withJSONObject: ["changes": [change], "cursor": seq, "hasMore": false])
        let page = try JSONDecoder().decode(ChangePage.self, from: json)
        try await SyncEngine(library: library, api: Server(page: page)).run()
    }

    private func makeLibrary() throws -> (TemporaryFolder, Library) {
        let folder = try TemporaryFolder()
        return (folder, try Library(documents: folder.url, data: folder.url.appending(path: "Data")))
    }

    @Test func undoesAIEditButKeepsMemo() async throws {
        let (folder, library) = try makeLibrary()
        try await receive(library, seq: 1, version: 1, body: "## 要点\n- 屈折", byAI: nil)
        #expect(library.aiRevision("m1") == nil)
        try await receive(library, seq: 2, version: 2, body: "## 要点\n- 屈折\n- 入射角", byAI: true)
        try await receive(library, seq: 3, version: 3, body: "## 要点\n- 屈折\n- 入射角\n- 焦点", byAI: true)
        // 続けて直されても、最初の本文に戻せる
        let revision = try #require(library.aiRevision("m1"))
        #expect(revision.body == "## 要点\n- 屈折" && revision.changed == ["- 入射角", "- 焦点"])
        #expect(library.aiLines("m1")?.isSuperset(of: ["- 入射角", "- 焦点"]) == true)

        var mine = try #require(library.minutes["m1"])
        mine.body = MinutesText.settingMemo("- 先生に聞く", in: mine.body)
        try library.save(mine)
        try library.undoAIRevision("m1")
        let undone = try #require(library.minutes["m1"])
        #expect(undone.body == "## 要点\n\n- 屈折\n\n## 自分のメモ\n\n- 先生に聞く")
        #expect(library.aiRevision("m1") == nil && library.sync.minutes["m1"]?.dirty == true)
        #expect(library.aiLines("m1")?.contains("- 入射角") != true)
        withExtendedLifetime(folder) {}
    }

    @Test func keepsAIEdit() async throws {
        let (folder, library) = try makeLibrary()
        try await receive(library, seq: 1, version: 1, body: "## 要点\n- 屈折", byAI: false)
        try await receive(library, seq: 2, version: 2, body: "## 要点\n- 屈折する", byAI: true)
        #expect(library.aiRevision("m1")?.changed == ["- 屈折する"])
        library.keepAIRevision("m1")
        #expect(library.aiRevision("m1") == nil && library.minutes["m1"]?.body == "## 要点\n- 屈折する")
        withExtendedLifetime(folder) {}
    }

    @Test func newMinutesFromAIHaveNothingToUndo() async throws {
        let (folder, library) = try makeLibrary()
        try await receive(library, seq: 1, version: 1, body: "## 要点\n- 屈折", byAI: true)
        #expect(library.minutes["m1"] != nil && library.aiRevision("m1") == nil)
        withExtendedLifetime(folder) {}
    }
}

/// クラスに見せるページ、AI が読む文字起こしと時間割、AI からの届け物。手元のサーバーがある時だけ行う。
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MINUTES_SERVER"] != nil))
struct ServerExtrasSyncTests {
    @Test func usesServerExtras() async throws {
        let environment = ProcessInfo.processInfo.environment
        let url = try #require(SyncClient.address(environment["MINUTES_SERVER"] ?? ""))
        let pairing = try await SyncClient.pair(url, password: environment["MINUTES_PASSWORD"] ?? "", name: "試験")
        let client = SyncClient(baseURL: url, token: pairing.token)
        let version = try await client.version()
        #expect(version == ServerFeatures.version)

        let page = try await client.share(title: "4月12日 理科「光」", body: "## 要点\n- 屈折", password: "abcd12", days: 7)
        #expect(page.path().hasPrefix("/s/") && page.lastPathComponent.count == 32)
        let id = page.lastPathComponent
        let shares = try await client.shares()
        let shared = try #require(shares.first { $0.id == id })
        #expect(shared.title == "4月12日 理科「光」" && shared.expiresAt > Date().timeIntervalSince1970 * 1000)
        // 合言葉なしでは、本文は見えない
        let (form, _) = try await URLSession.shared.data(from: page)
        #expect(!String(decoding: form, as: UTF8.self).contains("屈折"))
        try await client.removeShare(id)
        let left = try await client.shares()
        #expect(!left.contains { $0.id == id })

        try await client.saveTranscript("lesson-1", date: day("2027-04-12"), subject: "理科", text: "[00:05] 先生: 光は曲がる")
        try await client.removeTranscript("lesson-1")
        var timetable = Timetable()
        timetable[2, 1] = "理科"
        try await client.saveProfile(timetable: ProfileSnapshot.table(timetable), glossary: [ProfileSnapshot.Term(term: "屈折", readings: ["くっせつ"])])
        _ = try await client.inbox()
    }
}
