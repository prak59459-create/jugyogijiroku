import Foundation
import Testing
@testable import MinutesCore

/// AI からの届け物、AI が読む時間割と文字起こし、AI に貼る文
@Suite struct ServerExtrasTests {
    private func inbox() throws -> [InboxItem] {
        try JSONDecoder().decode([InboxItem].self, from: Data(#"""
            [{"id":"a1","kind":"cards","createdAt":1,"data":{"minutesId":"m1","subject":"理科",
              "cards":[{"front":"屈折","back":"光が曲がること"},{"front":"屈折","back":"同じ問い"},{"front":" ","back":"空"}]}},
             {"id":"a2","kind":"timetable","createdAt":2,"data":{"weekday":"水","period":3,"subject":"数学","week":"B"}},
             {"id":"a3","kind":"glossary","createdAt":3,"data":{"terms":[{"term":"屈折","reading":"くっせつ","subject":"理科"},{"term":"焦点"}]}},
             {"id":"a4","kind":"someday","createdAt":4,"data":{"x":1}}]
            """#.utf8))
    }

    @Test func readsInbox() throws {
        let items = try inbox()
        #expect(items.map(\.id) == ["a1", "a2", "a3", "a4"])
        guard case .cards(let cards) = items[0].content, case .timetable(let change) = items[1].content,
              case .glossary(let terms) = items[2].content, case .unknown = items[3].content
        else {
            Issue.record("届け物の種類が違う")
            return
        }
        // 同じ問いと空の問いは入れない
        let made = InboxApplier.cards(cards, minutes: nil)
        #expect(made.map(\.front) == ["屈折"] && made[0].id == Card.id(minutesId: "m1", front: "屈折") && made[0].subject == "理科")
        let minutes = Minutes(date: day("2027-04-12"), period: 2, subject: "物理", title: "光", body: "")
        #expect(InboxApplier.cards(cards, minutes: minutes).first?.minutesId == minutes.id)
        #expect(InboxApplier.cards(cards, minutes: minutes).first?.subject == "物理")

        var timetable = Timetable()
        timetable[4, 3] = "英語"
        let applied = InboxApplier.apply(change, to: &timetable)
        #expect(applied)
        #expect(timetable.subject(weekday: 4, period: 3, isWeekB: true) == "数学")
        #expect(timetable.subject(weekday: 4, period: 3, isWeekB: false) == "英語")
        let sunday = InboxItem.TimetableChange(weekday: "日", period: 1, subject: "数学", week: nil)
        let refused = !InboxApplier.apply(sunday, to: &timetable)
        #expect(refused)

        var glossary = Glossary(entries: [GlossaryEntry(word: "屈折", misheard: ["靴拙"])])
        let added = InboxApplier.apply(terms, to: &glossary)
        #expect(added == 1)
        #expect(glossary.entries.map(\.word) == ["屈折", "焦点"])
        #expect(glossary.entries[0].misheard == ["靴拙", "くっせつ"])
        let again = InboxApplier.apply(terms, to: &glossary)
        #expect(again == 0 && glossary.entries[0].misheard == ["靴拙", "くっせつ"])
    }

    @Test func writesTimetableForAI() throws {
        var timetable = Timetable()
        timetable[2, 1] = "国語"
        timetable[2, 2] = "数学"
        timetable[6, 6] = "情報"
        let table = ProfileSnapshot.table(timetable)
        #expect(table.periods.first == ProfileSnapshot.Period(number: 1, start: "8:50", end: "9:40"))
        #expect(table.days == ["月": ["国語", "数学", "", "", "", ""], "金": ["", "", "", "", "", "情報"]])
        #expect(table.weekB == nil)
        timetable.setSubject("体育", weekday: 2, period: 1, isWeekB: true)
        #expect(ProfileSnapshot.table(timetable).weekB?["月"] == ["体育", "数学", "", "", "", ""])
        let glossary = Glossary(entries: [GlossaryEntry(word: "屈折", misheard: ["くっせつ"], subject: "理科"), GlossaryEntry(word: "")])
        #expect(ProfileSnapshot.glossary(glossary) == [ProfileSnapshot.Term(term: "屈折", readings: ["くっせつ"], subject: "理科")])
        let json = String(decoding: try JSONEncoder().encode(table), as: UTF8.self)
        #expect(json.contains(#""start":"8:50""#))
    }

    @Test func writesTranscriptWithoutNames() {
        let transcript = Transcript(utterances: [
            Utterance(start: 65, end: 70, text: "田中さん、答えて"),
            Utterance(start: 80, end: 82, speaker: .student, text: "はい"),
            Utterance(start: 90, end: 91, text: ""),
            Utterance(start: 100, end: 101, text: "雑談", aside: true),
        ])
        var names = NameBook()
        names.detect(in: "田中さん")
        let text = TranscriptText.plain(transcript, names: names)
        #expect(text == "[01:05] 先生: ［名前1］さん、答えて\n[01:20] 生徒: はい")
    }

    @Test func writesTextToPasteIntoAI() {
        var names = NameBook()
        names.detect(in: "田中さん")
        let minutes = Minutes(date: day("2027-04-12"), period: 2, subject: "理科", title: "光の屈折", body: "## 要点\n- 田中さんの質問")
        let text = AIPaste.text(minutes, names: names)
        #expect(text.contains("4月12日（月） 2時間目 理科") && text.contains("# 光の屈折") && text.contains("- ［名前1］さんの質問"))
        #expect(!text.contains("田中") && text.contains("補った"))
    }
}

/// ほかの MCP サーバーを使う所
@Suite struct MCPClientTests {
    private let schema = #"""
        {"name":"search","description":"本を探す","inputSchema":{"type":"object","required":["query"],"properties":{
          "query":{"type":"string","description":"言葉"},"limit":{"type":"integer"},"exact":{"type":"boolean"},
          "sort":{"type":"string","enum":["new","old"]},"filters":{"type":"array"},"score":{"type":"number"}}}}
        """#

    @Test func readsToolAndMakesArguments() throws {
        let tool = MCPTool(try JSONDecoder().decode(JSONValue.self, from: Data(schema.utf8)))
        #expect(tool.name == "search" && tool.note == "本を探す")
        #expect(tool.fields.map(\.name) == ["query", "exact", "filters", "limit", "score", "sort"])
        #expect(tool.fields.map(\.kind) == [.text, .flag, .json, .integer, .number, .choice(["new", "old"])])
        #expect(tool.fields[0].required && tool.fields[0].note == "言葉" && !tool.fields[1].required)
        let arguments = tool.arguments(["query": " 光 ", "limit": "5", "exact": "true", "filters": #"[1, "a"]"#, "score": "0.5"])
        #expect(arguments == ["query": .string("光"), "limit": .number(5), "exact": .bool(true), "filters": .array([.number(1), .string("a")]), "score": .number(0.5)])
        // 触っていない項目は送らない
        #expect(tool.arguments(["query": "光"]) == ["query": .string("光")])
        #expect(tool.arguments(["limit": "5"]) == nil)
        #expect(tool.arguments(["query": "光", "limit": "五"]) == nil)
        #expect(tool.arguments(["query": "光", "filters": "[1,"]) == nil)
    }

    @Test func writesWholeNumbersAsIntegers() throws {
        let value: JSONValue = .object(["id": .number(3), "x": .number(0.25), "ok": .bool(true), "none": .null])
        let text = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        #expect(text.contains(#""id":3"#) && text.contains(#""x":0.25"#) && text.contains(#""none":null"#))
        #expect(try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) == value)
    }

    @Test func readsStreamsAndResults() {
        let stream = Data("event: message\r\ndata: {\"jsonrpc\":\"2.0\",\r\ndata: \"id\":1,\"result\":{}}\r\n\r\n: ping\n\ndata: {\"jsonrpc\":\"2.0\",\"method\":\"note\"}\n\n".utf8)
        let messages = MCPWire.messages(in: stream, contentType: "text/event-stream; charset=utf-8")
        #expect(messages.count == 2 && messages[0]["id"] == .number(1) && messages[1]["method"] == .string("note"))
        #expect(MCPWire.messages(in: Data(#"[{"id":1},{"id":2}]"#.utf8), contentType: "application/json").count == 2)
        let result: JSONValue = .object(["content": .array([
            .object(["type": .string("text"), "text": .string("見つかりました")]),
            .object(["type": .string("image"), "data": .string("...")]),
        ])])
        #expect(MCPWire.resultText(result) == "見つかりました\n\n（image は表示できません）")
        #expect(MCPWire.resultText(.object(["structuredContent": .object(["n": .number(2)])])) == #"{"n":2}"#)
    }

    @Test func preparesLogin() throws {
        let header = #"Bearer error="invalid_token", resource_metadata="https://mcp.example.com/.well-known/oauth-protected-resource/mcp""#
        #expect(MCPWire.resourceMetadata(header)?.absoluteString == "https://mcp.example.com/.well-known/oauth-protected-resource/mcp")
        #expect(MCPWire.resourceMetadata("Bearer") == nil)
        // RFC 7636 の例
        #expect(MCPWire.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(MCPWire.randomText().count == 43)
        let plain = MCPLogin.metadataURLs(try #require(URL(string: "https://auth.example.com")))
        #expect(plain.map(\.absoluteString) == [
            "https://auth.example.com/.well-known/oauth-authorization-server", "https://auth.example.com/.well-known/openid-configuration",
        ])
        let tenant = MCPLogin.metadataURLs(try #require(URL(string: "https://example.com/tenant1")))
        #expect(tenant.map(\.absoluteString) == [
            "https://example.com/.well-known/oauth-authorization-server/tenant1", "https://example.com/tenant1/.well-known/oauth-authorization-server",
            "https://example.com/.well-known/openid-configuration/tenant1", "https://example.com/tenant1/.well-known/openid-configuration",
        ])
        #expect(String(decoding: MCPLogin.form(["b": "x y", "a": "ä&="]), as: UTF8.self) == "a=%C3%A4%26%3D&b=x%20y")
    }

    @Test func talksToServer() async throws {
        _ = FakeMCP.registered
        let connection = MCPConnection(url: try #require(URL(string: "https://\(FakeMCP.host)/mcp")), tokens: MCPTokens(access: "key"))
        let tools = try await connection.tools()
        #expect(tools.map(\.name) == ["search"])
        let answer = try await connection.run("search", arguments: ["query": .string("光")])
        #expect(answer.text == "「光」の本が 3 冊" && !answer.isError)
        let seen = FakeMCP.log.values.filter { $0.host == FakeMCP.host }
        #expect(seen.map(\.method) == ["initialize", "notifications/initialized", "tools/list", "tools/call"])
        #expect(seen.dropFirst().allSatisfy { $0.session == "s1" && $0.version == "2025-03-26" })
        #expect(seen.first?.session == nil && seen.allSatisfy { $0.auth == "Bearer key" })
    }

    @Test func asksForLogin() async throws {
        _ = FakeMCP.registered
        let connection = MCPConnection(url: try #require(URL(string: "https://\(FakeMCP.lockedHost)/mcp")), tokens: nil)
        await #expect(throws: MCPFailure.needsLogin) { _ = try await connection.tools() }
    }
}

/// ほかの MCP サーバーの代わり。決まった名前のサーバーへの通信だけを受ける。
final class FakeMCP: URLProtocol {
    struct Seen: Sendable {
        var host: String
        var method: String
        var session: String?
        var version: String?
        var auth: String?
    }

    static let host = "mcp.test.invalid"
    static let lockedHost = "locked-mcp.test.invalid"
    static let log = Log<Seen>()
    static let registered: Bool = {
        URLProtocol.registerClass(FakeMCP.self)
        return true
    }()

    override class func canInit(with request: URLRequest) -> Bool {
        [host, lockedHost].contains(request.url?.host() ?? "")
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url ?? URL(fileURLWithPath: "/")
        let message = (try? JSONDecoder().decode(JSONValue.self, from: Self.body(of: request))) ?? .null
        let method = message["method"]?.text ?? ""
        FakeMCP.log.add(Seen(
            host: url.host() ?? "", method: method, session: request.value(forHTTPHeaderField: "Mcp-Session-Id"),
            version: request.value(forHTTPHeaderField: "MCP-Protocol-Version"), auth: request.value(forHTTPHeaderField: "Authorization")))
        var status = 200, headers = ["Content-Type": "application/json"], reply = Data()
        func answer(_ result: JSONValue) -> Data {
            let fields: [String: JSONValue] = ["jsonrpc": .string("2.0"), "id": message["id"] ?? .null, "result": result]
            return (try? JSONEncoder().encode(JSONValue.object(fields))) ?? Data()
        }
        if url.host() == FakeMCP.lockedHost {
            status = 401
            headers["WWW-Authenticate"] = #"Bearer resource_metadata="https://locked-mcp.test.invalid/.well-known/oauth-protected-resource""#
        } else {
            switch method {
            case "initialize":
                headers["Mcp-Session-Id"] = "s1"
                reply = answer(.object(["protocolVersion": .string("2025-03-26"), "capabilities": .object([:])]))
            case "notifications/initialized":
                status = 202
            case "tools/list":
                headers["Content-Type"] = "text/event-stream"
                let tool: JSONValue = .object(["name": .string("search"), "inputSchema": .object(["type": .string("object")])])
                let json = String(decoding: answer(.object(["tools": .array([tool])])), as: UTF8.self)
                reply = Data("event: message\ndata: \(json)\n\n".utf8)
            default:
                let query = message["params"]?["arguments"]?["query"]?.text ?? ""
                reply = answer(.object(["content": .array([.object(["type": .string("text"), "text": .string("「\(query)」の本が 3 冊")])])]))
            }
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)
        if let response { client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed) }
        client?.urlProtocol(self, didLoad: reply)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
