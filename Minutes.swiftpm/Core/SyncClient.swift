import Foundation
import MinutesEngine

public enum SyncError: Guided, Equatable {
    case badAddress
    case wrongPassword
    case locked
    case notConfigured
    case unauthorized
    case server(Int, String)

    public var errorDescription: String? {
        switch self {
        case .badAddress: "サーバーの URL が正しくありません。"
        case .wrongPassword: "パスワードが違います。"
        case .locked: "失敗が続いたため、15分ほど接続できません。"
        case .notConfigured: "サーバーに OWNER_PASSWORD が設定されていません。"
        case .unauthorized: "この端末の登録が解除されています。登録し直してください。"
        case .server(let status, let message): "サーバーのエラー（\(status)）: \(message)"
        }
    }

    public var step: NextStep? {
        switch self {
        case .badAddress, .wrongPassword, .notConfigured, .unauthorized: .server
        case .locked, .server: nil
        }
    }

    /// 通信や登録ではなく、送った内容に問題がある
    var isAboutContent: Bool {
        if case .server(let status, _) = self { return status == 400 || status == 413 }
        return false
    }
}

/// server/ の同期 API を呼ぶ
public struct SyncClient: SyncAPI {
    public struct Pairing: Decodable, Sendable {
        public var deviceId: String
        public var token: String
    }

    /// 接続中の AI
    public struct Grant: Decodable, Identifiable, Sendable {
        public var id: String
        public var clientName: String?
        var scope: [String]
    }

    public var baseURL: URL
    public var token: String

    public init(baseURL: URL, token: String) {
        self.baseURL = baseURL
        self.token = token
    }

    /// 「example.workers.dev/mcp」のような入力も受け付ける
    public static func address(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        if text.hasSuffix("/mcp") { text.removeLast(4) }
        guard let url = URL(string: text), let host = url.host(), !host.isEmpty else { return nil }
        // パスワードを送るので、手元での確認以外は暗号化を必須にする
        guard url.scheme == "https" || host == "127.0.0.1" || host == "localhost" else { return nil }
        return url
    }

    public static func pair(_ baseURL: URL, password: String, name: String) async throws -> Pairing {
        let client = SyncClient(baseURL: baseURL, token: "")
        do {
            return try await client.send("POST", "pair", body: ["password": password, "name": String(name.prefix(50))])
        } catch SyncError.unauthorized {
            throw SyncError.wrongPassword
        }
    }

    // MARK: 同期

    public func changes(since cursor: Int) async throws -> ChangePage {
        try await send("GET", "changes", query: ["since": "\(cursor)"])
    }

    private struct SaveBody<T: Encodable & Sendable>: Encodable, Sendable {
        var baseVersion: Int
        var data: T
    }

    public func save<T: Encodable & Sendable>(_ kind: RecordKind, id: String, baseVersion: Int, data: T) async throws -> SaveResult {
        try await send("PUT", "\(kind.rawValue)/\(id)", body: SaveBody(baseVersion: baseVersion, data: data))
    }

    public func delete(_ kind: RecordKind, id: String, baseVersion: Int) async throws -> Bool {
        try await accepted("DELETE", "\(kind.rawValue)/\(id)", query: ["baseVersion": "\(baseVersion)"], refused: [409])
    }

    private struct Decision: Encodable, Sendable {
        var approve: Bool
        var baseVersion: Int
    }

    public func decideDelete(_ kind: RecordKind, id: String, approve: Bool, baseVersion: Int) async throws -> Bool {
        let body = Decision(approve: approve, baseVersion: baseVersion)
        return try await accepted("POST", "\(kind.rawValue)/\(id)/delete-decision", body: body, refused: [404, 409])
    }

    // MARK: 版 2 から

    private struct VersionBody: Decodable {
        var version: Int
    }

    /// サーバーの版。版を答えない古いサーバーは 1。
    public func version() async throws -> Int {
        let (status, data) = try await request("GET", "version", query: [:], body: Nothing?.none)
        if status == 404 { return 1 }
        guard status == 200 else { throw error(status, data) }
        return try JSONDecoder().decode(VersionBody.self, from: data).version
    }

    public struct Share: Decodable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var expiresAt: Double
    }

    private struct ShareBody: Encodable, Sendable {
        var title: String
        var body: String
        var password: String
        var days: Int
    }

    private struct CreatedShare: Decodable {
        var id: String
        var path: String
    }

    /// クラスに見せるページを作り、その URL を返す
    public func share(title: String, body: String, password: String, days: Int) async throws -> URL {
        let created: CreatedShare = try await send("POST", "shares", body: ShareBody(title: title, body: body, password: password, days: days))
        return baseURL.appending(path: String(created.path.dropFirst()))
    }

    public func shares() async throws -> [Share] { try await send("GET", "shares") }

    public func removeShare(_ id: String) async throws {
        _ = try await accepted("DELETE", "shares/\(id)", refused: [])
    }

    private struct TranscriptBody: Encodable, Sendable {
        var date: String
        var subject: String
        var text: String
    }

    public func saveTranscript(_ id: String, date: Day, subject: String, text: String) async throws {
        _ = try await accepted("PUT", "transcripts/\(id)", body: TranscriptBody(date: date.description, subject: subject, text: text), refused: [])
    }

    public func removeTranscript(_ id: String) async throws {
        _ = try await accepted("DELETE", "transcripts/\(id)", refused: [])
    }

    private struct ProfileBody: Encodable, Sendable {
        var timetable: ProfileSnapshot.Table
        var glossary: [ProfileSnapshot.Term]
    }

    public func saveProfile(timetable: ProfileSnapshot.Table, glossary: [ProfileSnapshot.Term]) async throws {
        _ = try await accepted("PUT", "profile", body: ProfileBody(timetable: timetable, glossary: glossary), refused: [])
    }

    public func inbox() async throws -> [InboxItem] { try await send("GET", "inbox") }

    public func removeFromInbox(_ id: String) async throws {
        _ = try await accepted("DELETE", "inbox/\(id)", refused: [])
    }

    // MARK: 接続の管理

    public func grants() async throws -> [Grant] { try await send("GET", "grants") }

    public func revokeGrant(_ id: String) async throws {
        _ = try await accepted("DELETE", "grants/\(id)", refused: [])
    }

    public func removeDevice(_ id: String) async throws {
        _ = try await accepted("DELETE", "devices/\(id)", refused: [])
    }

    // MARK: 通信

    private struct Nothing: Encodable, Sendable {}

    private func send<T: Decodable>(_ method: String, _ path: String, query: [String: String] = [:]) async throws -> T {
        try await send(method, path, query: query, body: Nothing?.none)
    }

    private func send<T: Decodable, B: Encodable & Sendable>(
        _ method: String, _ path: String, query: [String: String] = [:], body: B?
    ) async throws -> T {
        let (status, data) = try await request(method, path, query: query, body: body)
        guard status == 200 else { throw error(status, data) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func accepted(_ method: String, _ path: String, query: [String: String] = [:], refused: Set<Int>) async throws -> Bool {
        try await accepted(method, path, query: query, body: Nothing?.none, refused: refused)
    }

    private func accepted<B: Encodable & Sendable>(
        _ method: String, _ path: String, query: [String: String] = [:], body: B?, refused: Set<Int>
    ) async throws -> Bool {
        let (status, data) = try await request(method, path, query: query, body: body)
        if refused.contains(status) { return false }
        guard status == 204 else { throw error(status, data) }
        return true
    }

    private func request<B: Encodable & Sendable>(
        _ method: String, _ path: String, query: [String: String], body: B?
    ) async throws -> (Int, Data) {
        var url = baseURL.appending(path: "api/\(path)")
        if !query.isEmpty { url.append(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) }) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = method
        if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    private struct ErrorBody: Decodable {
        var error: String
    }

    private func error(_ status: Int, _ data: Data) -> SyncError {
        switch status {
        case 401: .unauthorized
        case 429: .locked
        case 503: .notConfigured
        default: .server(status, (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error ?? "応答を読めません")
        }
    }
}
