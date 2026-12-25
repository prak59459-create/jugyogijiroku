import CryptoKit
import Foundation
import MinutesEngine

/// JSON の値。MCP の道具の引数と結果に使う。
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let flag = try? value.decode(Bool.self) {
            self = .bool(flag)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let text = try? value.decode(String.self) {
            self = .string(text)
        } else if let list = try? value.decode([JSONValue].self) {
            self = .array(list)
        } else {
            self = .object(try value.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .bool(let flag): try value.encode(flag)
        case .number(let number):
            // id などの整数は、整数の形で書く（1.0 ではなく 1）
            if number.rounded() == number, abs(number) < 1e15 { try value.encode(Int64(number)) } else { try value.encode(number) }
        case .string(let text): try value.encode(text)
        case .array(let list): try value.encode(list)
        case .object(let fields): try value.encode(fields)
        }
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let fields) = self { return fields[key] }
        return nil
    }

    public var text: String? {
        if case .string(let text) = self { return text }
        return nil
    }

    public var list: [JSONValue] {
        if case .array(let list) = self { return list }
        return []
    }
}

/// ほかの MCP サーバーの道具
public struct MCPTool: Identifiable, Equatable, Sendable {
    public struct Field: Identifiable, Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case text, number, integer, flag
            case choice([String])
            /// 配列や入れ子。JSON で書いてもらう。
            case json
        }

        public var name: String
        public var kind: Kind
        public var note: String
        public var required: Bool
        public var id: String { name }
    }

    public var name: String
    public var note: String
    public var fields: [Field]
    public var id: String { name }

    init(_ value: JSONValue) {
        name = value["name"]?.text ?? ""
        note = value["description"]?.text ?? ""
        let schema = value["inputSchema"]
        let required = Set(schema?["required"]?.list.compactMap(\.text) ?? [])
        var fields: [Field] = []
        if case .object(let properties)? = schema?["properties"] {
            for (key, property) in properties.sorted(by: { $0.key < $1.key }) {
                let kind: Field.Kind
                let choices = property["enum"]?.list.compactMap(\.text) ?? []
                switch property["type"]?.text {
                case _ where !choices.isEmpty: kind = .choice(choices)
                case "string"?: kind = .text
                case "number"?: kind = .number
                case "integer"?: kind = .integer
                case "boolean"?: kind = .flag
                default: kind = .json
                }
                fields.append(Field(name: key, kind: kind, note: property["description"]?.text ?? "", required: required.contains(key)))
            }
        }
        // 必要な項目を先に
        self.fields = fields.filter(\.required) + fields.filter { !$0.required }
    }

    /// 入力欄の文字を、道具の引数にする。読めない値は nil。
    public func arguments(_ inputs: [String: String]) -> [String: JSONValue]? {
        var result: [String: JSONValue] = [:]
        for field in fields {
            let raw = inputs[field.name]
            let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // オンとオフは、触った時か、必須の時だけ送る
            if field.kind == .flag {
                if raw != nil || field.required { result[field.name] = .bool(text == "true") }
                continue
            }
            if text.isEmpty {
                if field.required { return nil }
                continue
            }
            switch field.kind {
            case .text, .choice: result[field.name] = .string(text)
            case .number:
                guard let number = Double(text) else { return nil }
                result[field.name] = .number(number)
            case .integer:
                guard let number = Int(text) else { return nil }
                result[field.name] = .number(Double(number))
            case .flag: break
            case .json:
                guard let value = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) else { return nil }
                result[field.name] = value
            }
        }
        return result
    }
}

/// MCP の通信の、読み書きだけの部分
enum MCPWire {
    /// JSON か、text/event-stream の data: 行から、JSON-RPC のメッセージを取り出す
    static func messages(in data: Data, contentType: String?) -> [JSONValue] {
        let decoder = JSONDecoder()
        if contentType?.contains("text/event-stream") != true, let value = try? decoder.decode(JSONValue.self, from: data) {
            if case .array(let list) = value { return list }
            return [value]
        }
        var messages: [JSONValue] = [], lines: [String] = []
        func flush() {
            if !lines.isEmpty, let value = try? decoder.decode(JSONValue.self, from: Data(lines.joined(separator: "\n").utf8)) { messages.append(value) }
            lines = []
        }
        for raw in String(decoding: data, as: UTF8.self).components(separatedBy: "\n") {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            if line.isEmpty {
                flush()
            } else if line.hasPrefix("data:") {
                lines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
            }
        }
        flush()
        return messages
    }

    /// tools/call の結果を、読める文にする
    static func resultText(_ result: JSONValue) -> String {
        let parts = (result["content"]?.list ?? []).compactMap { item -> String? in
            switch item["type"]?.text {
            case "text"?: return item["text"]?.text
            case "resource"?: return item["resource"]?["text"]?.text
            default: return item["type"]?.text.map { "（\($0) は表示できません）" }
            }
        }
        if !parts.isEmpty { return parts.joined(separator: "\n\n") }
        if let structured = result["structuredContent"], let data = try? JSONEncoder().encode(structured) { return String(decoding: data, as: UTF8.self) }
        return ""
    }

    /// WWW-Authenticate の resource_metadata
    static func resourceMetadata(_ header: String?) -> URL? {
        guard let header, let match = header.firstMatch(of: #/resource_metadata="([^"]+)"/#) else { return nil }
        return URL(string: String(match.1))
    }

    /// PKCE の code_challenge
    static func challenge(_ verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func randomText(_ bytes: Int = 32) -> String {
        Data((0..<bytes).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// ログインして得た鍵
public struct MCPTokens: Codable, Equatable, Sendable {
    public var access: String
    public var refresh: String?
    var expires: Date?
    var clientID: String?
    var tokenEndpoint: URL?

    public init(access: String, refresh: String? = nil, expires: Date? = nil, clientID: String? = nil, tokenEndpoint: URL? = nil) {
        self.access = access
        self.refresh = refresh
        self.expires = expires
        self.clientID = clientID
        self.tokenEndpoint = tokenEndpoint
    }
}

public enum MCPFailure: LocalizedError, Equatable {
    case needsLogin
    case http(Int)
    case rpc(String)
    case badReply

    public var errorDescription: String? {
        switch self {
        case .needsLogin: "このサーバーは、ログインが必要です。"
        case .http(let status): "サーバーのエラー（\(status)）"
        case .rpc(let message): "道具のエラー: \(message)"
        case .badReply: "サーバーの返事を読めませんでした。"
        }
    }
}

/// ほかの MCP サーバーにつなぐ（Streamable HTTP）
public actor MCPConnection {
    public let url: URL
    public private(set) var tokens: MCPTokens?
    private var session: String?
    private var version = "2025-06-18"
    /// 版が決まった後は、毎回その版を伝える
    private var hasVersion = false
    private var isReady = false
    private var nextID = 1

    public init(url: URL, tokens: MCPTokens?) {
        self.url = url
        self.tokens = tokens
    }

    public func tools() async throws -> [MCPTool] {
        try await prepare()
        var tools: [MCPTool] = [], cursor: String?
        repeat {
            var params: [String: JSONValue] = [:]
            if let cursor { params["cursor"] = .string(cursor) }
            let result = try await call("tools/list", params)
            tools += result["tools"]?.list.map(MCPTool.init) ?? []
            cursor = result["nextCursor"]?.text
        } while cursor != nil && tools.count < 500
        return tools
    }

    public func run(_ tool: String, arguments: [String: JSONValue]) async throws -> (text: String, isError: Bool) {
        try await prepare()
        let result = try await call("tools/call", ["name": .string(tool), "arguments": .object(arguments)])
        return (MCPWire.resultText(result), result["isError"] == .bool(true))
    }

    private func prepare() async throws {
        guard !isReady else { return }
        let client: [String: JSONValue] = ["name": .string("jugyogijiroku"), "version": .string("1")]
        let result = try await call("initialize", ["protocolVersion": .string(version), "capabilities": .object([:]), "clientInfo": .object(client)])
        if let agreed = result["protocolVersion"]?.text { version = agreed }
        hasVersion = true
        _ = try await post(.object(["jsonrpc": .string("2.0"), "method": .string("notifications/initialized")]))
        isReady = true
    }

    private func call(_ method: String, _ params: [String: JSONValue]) async throws -> JSONValue {
        let id = nextID
        nextID += 1
        let message: JSONValue = .object(["jsonrpc": .string("2.0"), "id": .number(Double(id)), "method": .string(method), "params": .object(params)])
        var (data, response) = try await post(message)
        if response.statusCode == 401, try await refresh() { (data, response) = try await post(message) }
        if response.statusCode == 401 { throw MCPFailure.needsLogin }
        // セッションが切れた時は、最初からやり直す
        if response.statusCode == 404, session != nil, method != "initialize" {
            session = nil
            isReady = false
            hasVersion = false
            try await prepare()
            (data, response) = try await post(message)
        }
        guard (200..<300).contains(response.statusCode) else { throw MCPFailure.http(response.statusCode) }
        if let given = response.value(forHTTPHeaderField: "Mcp-Session-Id") { session = given }
        let messages = MCPWire.messages(in: data, contentType: response.value(forHTTPHeaderField: "Content-Type"))
        guard let reply = messages.first(where: { $0["id"] == .number(Double(id)) }) else { throw MCPFailure.badReply }
        if let error = reply["error"] { throw MCPFailure.rpc(error["message"]?.text ?? "不明") }
        guard let result = reply["result"] else { throw MCPFailure.badReply }
        return result
    }

    private func post(_ message: JSONValue) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if hasVersion { request.setValue(version, forHTTPHeaderField: "MCP-Protocol-Version") }
        if let session { request.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
        if let access = tokens?.access, !access.isEmpty { request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(message)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MCPFailure.badReply }
        return (data, http)
    }

    private struct TokenReply: Decodable {
        var access_token: String
        var refresh_token: String?
        var expires_in: Double?
    }

    /// 鍵の期限が切れていたら取り直す。取り直せたら true。
    private func refresh() async throws -> Bool {
        guard let refresh = tokens?.refresh, let endpoint = tokens?.tokenEndpoint, let client = tokens?.clientID else { return false }
        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = MCPLogin.form(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": client, "resource": url.absoluteString])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let reply = try? JSONDecoder().decode(TokenReply.self, from: data) else { return false }
        tokens?.access = reply.access_token
        tokens?.refresh = reply.refresh_token ?? refresh
        tokens?.expires = reply.expires_in.map { Date().addingTimeInterval($0) }
        return true
    }
}

/// MCP の OAuth（動的なクライアント登録と PKCE）
public enum MCPLogin {
    public static let callbackScheme = "jugyogijiroku"
    static let redirect = "jugyogijiroku://oauth"

    public struct Plan: Sendable {
        public var authorize: URL
        var verifier: String
        public var state: String
        var clientID: String
        var tokenEndpoint: URL
    }

    private struct ResourceMetadata: Decodable {
        var authorization_servers: [String]?
    }

    private struct ServerMetadata: Decodable {
        var authorization_endpoint: String
        var token_endpoint: String
        var registration_endpoint: String?
    }

    private struct Registered: Decodable {
        var client_id: String
    }

    private struct TokenReply: Decodable {
        var access_token: String
        var refresh_token: String?
        var expires_in: Double?
    }

    /// RFC 8414 の場所から、だめなら OpenID の場所から読む
    private static func serverMetadata(_ issuer: URL) async throws -> ServerMetadata {
        for url in metadataURLs(issuer) {
            guard let fetched = try? await URLSession.shared.data(from: url), (fetched.1 as? HTTPURLResponse)?.statusCode == 200,
                  let meta = try? JSONDecoder().decode(ServerMetadata.self, from: fetched.0)
            else { continue }
            return meta
        }
        throw MCPFailure.badReply
    }

    /// 認可サーバーの説明がありそうな場所。issuer にパスがあれば、.well-known の後ろに付ける。
    static func metadataURLs(_ issuer: URL) -> [URL] {
        let path = issuer.path(percentEncoded: true)
        let tail = path == "/" ? "" : path
        guard var parts = URLComponents(url: issuer, resolvingAgainstBaseURL: false) else { return [] }
        parts.query = nil
        parts.fragment = nil
        return ["/.well-known/oauth-authorization-server", "/.well-known/openid-configuration"].flatMap { (known: String) -> [URL] in
            var inserted = parts
            inserted.percentEncodedPath = known + tail
            var appended = parts
            appended.percentEncodedPath = (tail.hasSuffix("/") ? String(tail.dropLast()) : tail) + known
            return [inserted.url, tail.isEmpty ? nil : appended.url].compactMap { $0 }
        }
    }

    static func form(_ fields: [String: String]) -> Data {
        // 英数字だけを残す（CharacterSet.alphanumerics は「ä」なども含むので使わない）
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let text = fields.sorted { $0.key < $1.key }.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&")
        return Data(text.utf8)
    }

    /// ログインの画面の URL などを用意する
    public static func plan(for server: URL) async throws -> Plan {
        // 1. どの認可サーバーかを、401 の答えか、決まった場所から知る
        var probe = URLRequest(url: server)
        probe.httpMethod = "POST"
        probe.setValue("application/json", forHTTPHeaderField: "Content-Type")
        probe.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        probe.httpBody = Data("{}".utf8)
        let (_, answer) = try await URLSession.shared.data(for: probe)
        let header = (answer as? HTTPURLResponse)?.value(forHTTPHeaderField: "WWW-Authenticate")
        let origin = URL(string: "/", relativeTo: server)?.absoluteURL ?? server
        let metadataURL = MCPWire.resourceMetadata(header) ?? origin.appending(path: ".well-known/oauth-protected-resource")
        let issuer: URL
        if let fetched = try? await URLSession.shared.data(from: metadataURL), (fetched.1 as? HTTPURLResponse)?.statusCode == 200,
           let first = (try? JSONDecoder().decode(ResourceMetadata.self, from: fetched.0))?.authorization_servers?.first, let url = URL(string: first) {
            issuer = url
        } else {
            issuer = origin
        }
        // 2. 認可サーバーの入り口
        let meta = try await serverMetadata(issuer)
        guard let authorize = URL(string: meta.authorization_endpoint), let token = URL(string: meta.token_endpoint),
              let registration = meta.registration_endpoint.flatMap({ URL(string: $0) })
        else { throw MCPFailure.badReply }
        // 3. このアプリを登録する
        var register = URLRequest(url: registration)
        register.httpMethod = "POST"
        register.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: JSONValue = .object([
            "client_name": .string("授業議事録"),
            "redirect_uris": .array([.string(redirect)]),
            "grant_types": .array([.string("authorization_code"), .string("refresh_token")]),
            "response_types": .array([.string("code")]),
            "token_endpoint_auth_method": .string("none"),
        ])
        register.httpBody = try JSONEncoder().encode(body)
        let (registered, _) = try await URLSession.shared.data(for: register)
        let client = try JSONDecoder().decode(Registered.self, from: registered).client_id
        // 4. ログインの画面
        let verifier = MCPWire.randomText(), state = MCPWire.randomText(16)
        guard var parts = URLComponents(url: authorize, resolvingAgainstBaseURL: false) else { throw MCPFailure.badReply }
        let given = parts.queryItems ?? []
        parts.queryItems = given + [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: client),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "code_challenge", value: MCPWire.challenge(verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "resource", value: server.absoluteString),
        ]
        guard let page = parts.url else { throw MCPFailure.badReply }
        return Plan(authorize: page, verifier: verifier, state: state, clientID: client, tokenEndpoint: token)
    }

    /// ログインの画面から戻ってきた URL で、鍵を受け取る
    public static func finish(_ plan: Plan, callback: URL, server: URL) async throws -> MCPTokens {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == plan.state, let code = items.first(where: { $0.name == "code" })?.value else {
            throw MCPFailure.needsLogin
        }
        var request = URLRequest(url: plan.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form([
            "grant_type": "authorization_code", "code": code, "redirect_uri": redirect, "client_id": plan.clientID,
            "code_verifier": plan.verifier, "resource": server.absoluteString,
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw MCPFailure.http((response as? HTTPURLResponse)?.statusCode ?? 0) }
        let reply = try JSONDecoder().decode(TokenReply.self, from: data)
        return MCPTokens(
            access: reply.access_token, refresh: reply.refresh_token, expires: reply.expires_in.map { Date().addingTimeInterval($0) },
            clientID: plan.clientID, tokenEndpoint: plan.tokenEndpoint)
    }
}

/// アプリから使う、ほかの MCP サーバー
public struct ExternalServer: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var url: URL

    public init(id: UUID = UUID(), name: String, url: URL) {
        self.id = id
        self.name = name
        self.url = url
    }
}
