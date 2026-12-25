import Foundation
import MinutesEngine

public struct RemoteChange: Decodable, Sendable {
    public enum Content: Sendable {
        case minutes(Minutes)
        case homework(Homework)
        case deleted
    }

    public var id: String
    public var kind: RecordKind
    public var version: Int
    var seq: Int
    public var deleteRequested: Bool
    public var content: Content
    /// AI が MCP で書いた版
    public var byAI = false

    private enum CodingKeys: String, CodingKey {
        case id, kind, data, version, seq, deleteRequested, deleted, byAI
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .id)
        kind = try fields.decode(RecordKind.self, forKey: .kind)
        version = try fields.decode(Int.self, forKey: .version)
        seq = try fields.decode(Int.self, forKey: .seq)
        deleteRequested = try fields.decode(Bool.self, forKey: .deleteRequested)
        byAI = try fields.decodeIfPresent(Bool.self, forKey: .byAI) ?? false
        if try fields.decode(Bool.self, forKey: .deleted) {
            content = .deleted
        } else if kind == .minutes {
            var item = try fields.decode(Minutes.self, forKey: .data)
            item.id = id
            content = .minutes(item)
        } else {
            var item = try fields.decode(Homework.self, forKey: .data)
            item.id = id
            content = .homework(item)
        }
    }
}

public struct ChangePage: Decodable, Sendable {
    public var changes: [RemoteChange]
    public var cursor: Int
    var hasMore: Bool
}

public struct SaveResult: Decodable, Equatable, Sendable {
    /// 衝突した時は、送った内容がこの新しい id で保存されている
    public var id: String
    public var version: Int
    var conflict: Bool
}

public protocol SyncAPI: Sendable {
    public func changes(since cursor: Int) async throws -> ChangePage
    public func save<T: Encodable & Sendable>(_ kind: RecordKind, id: String, baseVersion: Int, data: T) async throws -> SaveResult
    /// サーバー側で変更されていて消せなかった時は false
    public func delete(_ kind: RecordKind, id: String, baseVersion: Int) async throws -> Bool
    /// AI の削除依頼への返事。依頼がなくなっていた時や、その後に変更された時は false。
    public func decideDelete(_ kind: RecordKind, id: String, approve: Bool, baseVersion: Int) async throws -> Bool
}

/// 端末の議事録とサーバーを揃える。先に送り、そのあと受け取る。
@MainActor
public struct SyncEngine {
    public let library: Library
    public let api: any SyncAPI

    public init(library: Library, api: any SyncAPI) {
        self.library = library
        self.api = api
    }

    public func run() async throws {
        let refused = try await push()
        try await pull()
        if let refused { throw refused }
    }

    /// AI の削除依頼に返事をする
    public func decideDelete(_ kind: RecordKind, id: String, approve: Bool) async throws {
        guard let meta = library.sync[kind, id] else { return }
        if try await api.decideDelete(kind, id: id, approve: approve, baseVersion: meta.version) {
            if approve {
                try library.updateSync { $0[kind, id] = nil }
                try library.remove(kind, id: id)
            } else {
                try library.updateSync { $0[kind, id]?.deleteRequested = false }
            }
        }
        try await run()
    }

    // MARK: 送信

    /// 受け付けられなかった記録があれば、その理由を返す。ほかの記録の同期は続ける。
    private func push() async throws -> SyncError? {
        var refused: SyncError?
        let bodies = library.dirtyItems.compactMap { $0.kind == .minutes ? library.minutes[$0.id]?.body : library.homework[$0.id]?.text }
        try library.updateNames { names in bodies.forEach { names.detect(in: $0) } }

        for (kind, id) in library.dirtyItems {
            do {
                try await push(kind, id)
            } catch let error as SyncError where error.isAboutContent {
                refused = error
            }
        }
        return refused
    }

    private func push(_ kind: RecordKind, _ id: String) async throws {
        guard let meta = library.sync[kind, id], meta.dirty else { return }
        if meta.deleted {
            // 消せなかった時は、サーバーで変更されている。削除をやめ、受信で元に戻す。
            _ = try await api.delete(kind, id: id, baseVersion: meta.version)
            return try library.updateSync { $0[kind, id] = nil }
        }
        let names = library.names
        switch kind {
        case .minutes:
            guard let item = library.minutes[id] else { return }
            let result = try await api.save(kind, id: id, baseVersion: meta.version, data: item.masked(by: names))
            try saved(kind, id, result, current: library.minutes[id].map { $0 == item && library.names == names })
        case .homework:
            guard let item = library.homework[id] else { return }
            let result = try await api.save(kind, id: id, baseVersion: meta.version, data: item.masked(by: names))
            try saved(kind, id, result, current: library.homework[id].map { $0 == item && library.names == names })
        }
    }

    /// current は、送っている間に端末側が変わっていなければ true、変わっていれば false、削除されていれば nil
    private func saved(_ kind: RecordKind, _ id: String, _ result: SaveResult, current: Bool?) throws {
        try library.updateSync { state in
            var meta = state[kind, id] ?? SyncMeta()
            meta.version = result.version
            meta.dirty = current != true
            if result.id != id { state[kind, id] = nil }
            state[kind, result.id] = meta
        }
        if result.id != id { try library.rename(kind, from: id, to: result.id) }
    }

    // MARK: 受信

    private func pull() async throws {
        while true {
            let page = try await api.changes(since: library.sync.cursor)
            var state = library.sync
            var stopped = false
            for change in page.changes {
                // 端末で編集した直後の記録には上書きしない。次の同期で先に送り、両方を残す。
                if state[change.kind, change.id]?.dirty == true {
                    stopped = true
                    break
                }
                try apply(change, to: &state)
                state.cursor = change.seq
            }
            try library.updateSync { $0 = state }
            if stopped || !page.hasMore { return }
        }
    }

    private func apply(_ change: RemoteChange, to state: inout SyncState) throws {
        let isNew = state[change.kind, change.id]?.version != change.version
        switch change.content {
        case .deleted:
            try library.remove(change.kind, id: change.id)
            state[change.kind, change.id] = nil
            return
        case .minutes(let item):
            if isNew { try library.apply(item.unmasked(by: library.names), byAI: change.byAI) }
        case .homework(let item):
            if isNew { try library.apply(item.unmasked(by: library.names)) }
        }
        state[change.kind, change.id] = SyncMeta(version: change.version, deleteRequested: change.deleteRequested)
    }
}
