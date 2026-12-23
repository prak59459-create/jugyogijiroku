import Foundation
import Testing
@testable import MinutesCore

/// 決めた返事を順に返す、にせの AI
private final class FakeCloud: URLProtocol, @unchecked Sendable {
    struct Answer {
        var status = 200
        var headers: [String: String] = [:]
        var body = ""
        /// 返事の代わりに、通信を失敗させる
        var error: URLError?
    }

    /// 返事のこの所で、画面が変わるだけの間をあける
    static let pause = "<少し待つ>"

    nonisolated(unsafe) static var answers: [Answer] = []
    nonisolated(unsafe) static var requests: [[String: Any]] = []

    static func session(_ answers: [Answer]) -> URLSession {
        FakeCloud.answers = answers
        requests = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeCloud.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = Data(), part = [UInt8](repeating: 0, count: 4096)
        if let stream = request.httpBodyStream {
            stream.open()
            while case let count = stream.read(&part, maxLength: part.count), count > 0 { body += part[..<count] }
        }
        FakeCloud.requests.append((try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:])
        let answer = FakeCloud.answers.isEmpty ? Answer(status: 400) : FakeCloud.answers.removeFirst()
        if let error = answer.error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for (index, text) in answer.body.components(separatedBy: FakeCloud.pause).enumerated() {
            if index > 0 { Thread.sleep(forTimeInterval: 0.4) }
            // 行や文字の途中で分かれて届くことがある
            let data = Data(text.utf8)
            for start in stride(from: 0, to: data.count, by: 7) { client?.urlProtocol(self, didLoad: data[start..<min(start + 7, data.count)]) }
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// 書けた所から順に届く時の 1 件
private func event(_ json: String) -> String { "event: x\r\ndata: \(json)\r\n\r\n" }

private func quoted(_ text: String) -> String { String(decoding: (try? JSONEncoder().encode(text)) ?? Data(), as: UTF8.self) }

/// にせの AI は 1 つしかないので、順に動かす
@Suite(.serialized) struct CloudWriterTests {
    @Suite(.serialized) struct OpenAI {
        private func write(_ answers: FakeCloud.Answer...) async throws -> (text: String, progress: [GenerationProgress]) {
            var progress: [GenerationProgress] = []
            let session = FakeCloud.session(answers), prompt = Prompt(system: "決まり", user: "授業")
            let text = try await OpenAIWriter.generate(prompt: prompt, model: "m", key: "k", session: session) { progress.append($0) }
            return (text, progress)
        }

        private func failure(_ answer: FakeCloud.Answer) async -> CloudFailure.Reason? {
            do {
                _ = try await write(answer)
                return nil
            } catch {
                return (error as? CloudFailure)?.reason
            }
        }

        /// 考えたことと書きかけの文章が、できあがる前に届く
        @Test func showsTextAsItArrives() async throws {
            let events = [
                event(#"{"type":"response.created","response":{"output":[],"incomplete_details":null,"error":null}}"#),
                event(#"{"type":"response.reasoning_summary_part.added","part":{"type":"summary_text","text":""}}"#),
                FakeCloud.pause,
                event(#"{"type":"response.reasoning_summary_text.delta","delta":"宿題を"}"#),
                FakeCloud.pause,
                event(#"{"type":"response.reasoning_summary_text.done","text":"宿題を"}"#),
                event(#"{"type":"response.reasoning_summary_part.added","part":{"type":"summary_text","text":""}}"#),
                event(#"{"type":"response.reasoning_summary_text.delta","delta":"探す"}"#),
                event(#"{"type":"response.output_item.added","item":{"type":"message","content":[]}}"#),
                event(###"{"type":"response.output_text.delta","delta":"## 要点\n"}"###),
                FakeCloud.pause,
                event(#"{"type":"response.output_text.delta","delta":"- 光"}"#),
                event(#"{"type":"response.completed","response":{"output":[],"incomplete_details":null,"error":null}}"#),
            ]
            let result = try await write(.init(body: events.joined()))
            #expect(result.text == "## 要点\n- 光")
            #expect(result.progress.contains(.thinking("宿題を", nil)))
            #expect(result.progress.contains(.thinking("宿題を\n\n探す", nil)))
            #expect(result.progress.contains(.writing("## 要点\n")))
            #expect(result.progress.last == .writing("## 要点\n- 光"))
            let request = try #require(FakeCloud.requests.first)
            #expect(request["stream"] as? Bool == true && request["store"] as? Bool == false && request["input"] as? String == "授業")
            #expect((request["reasoning"] as? [String: Any])?["summary"] as? String == "auto")
        }

        /// 本人確認をしていないと断られるものは、頼まずにやり直す
        @Test func asksAgainWithoutRefusedParts() async throws {
            func refusal(_ part: String) -> FakeCloud.Answer {
                .init(status: 400, body: #"{"error":{"message":"must be verified","param":"\#(part)"}}"#)
            }
            let whole = ##"{"output":[{"type":"message","content":[{"type":"output_text","text":"# 光"}]}]}"##
            let result = try await write(refusal("reasoning.summary"), refusal("stream"), .init(body: whole))
            #expect(result.text == "# 光" && FakeCloud.requests.count == 3)
            #expect((FakeCloud.requests[1]["reasoning"] as? [String: Any])?["summary"] == nil && FakeCloud.requests[1]["stream"] as? Bool == true)
            #expect(FakeCloud.requests[2]["stream"] as? Bool == false)
            #expect(await failure(refusal("model")) == .server(400, "must be verified"))
        }

        @Test func explainsFailures() async {
            #expect(await failure(.init(status: 401, body: "{}")) == .key)
            #expect(await failure(.init(status: 429, body: "{}")) == .quota(nil))
            #expect(await failure(.init(body: event(#"{"type":"error","message":"混んでいます"}"#))) == .stopped("混んでいます"))
            let failed = event(#"{"type":"response.failed","response":{"output":[],"error":{"code":"server_error","message":"失敗"}}}"#)
            #expect(await failure(.init(body: failed)) == .stopped("失敗"))
            let cut = event(#"{"type":"response.incomplete","response":{"output":[],"incomplete_details":{"reason":"max_output_tokens"}}}"#)
            #expect(await failure(.init(body: cut)) == .unfinished("max_output_tokens"))
            // 終わりの知らせが来ないまま切れた
            #expect(await failure(.init(body: event(#"{"type":"response.output_text.delta","delta":"光"}"#))) == .unfinished("接続が切れました"))
        }

        @Test func readsAnswer() throws {
            let answer = ##"{"output":[{"type":"reasoning"},{"type":"message","content":[{"type":"output_text","text":"# 光"},{"type":"output_text","text":"の性質"}]}]}"##
            #expect(try OpenAIWriter.text(from: Data(answer.utf8)) == "# 光の性質")
            let cut = #"{"output":[],"incomplete_details":{"reason":"max_output_tokens"}}"#
            #expect(throws: CloudFailure.self) { try OpenAIWriter.text(from: Data(cut.utf8)) }
        }
    }

    @Suite(.serialized) struct Groq {
        private static let source = MinutesSource(
            lesson: "2027-04-12（月）2時間目 理科", title: "文字起こし",
            lines: (0..<100).map { "[\(Clock.text(Double($0) * 30))] " + String(repeating: "光", count: 150) },
            words: ["屈折"], schedule: [], headings: ["要点"])

        private func write(_ answers: FakeCloud.Answer...) async throws -> (text: String, progress: [GenerationProgress]) {
            let log = Log<GenerationProgress>(), session = FakeCloud.session(answers)
            let text = try await GroqWriter(model: "m", key: "k", session: session) { log.add($0) }.write(Groq.source)
            return (text, log.values)
        }

        private func failure(_ answers: FakeCloud.Answer...) async -> CloudFailure.Reason? {
            do {
                _ = try await GroqWriter(model: "m", key: "k", session: FakeCloud.session(answers)) { _ in }.write(Groq.source)
                return nil
            } catch {
                return (error as? CloudFailure)?.reason
            }
        }

        private func answer(thinking: String, _ text: String, end: String = "stop") -> FakeCloud.Answer {
            func chunk(_ delta: String, end: String = "null") -> String {
                event(#"{"id":"c","choices":[{"index":0,"delta":\#(delta),"logprobs":null,"finish_reason":\#(end)}],"x_groq":{"id":"r"}}"#)
            }
            let parts = [
                chunk(#"{"role":"assistant","content":""}"#), FakeCloud.pause,
                chunk(#"{"reasoning":\#(quoted(thinking)),"channel":"analysis"}"#), FakeCloud.pause,
                chunk(#"{"content":\#(quoted(String(text.prefix(2))))}"#), FakeCloud.pause,
                chunk(#"{"content":\#(quoted(String(text.dropFirst(2))))}"#), chunk("{}", end: quoted(end)), "data: [DONE]\r\n\r\n",
            ]
            return .init(body: parts.joined())
        }

        /// 1 分に送れる長さを超えた時に、Groq が返すもの
        private func tooLong(_ requested: Int, limit: Int = 8000) -> FakeCloud.Answer {
            let message = "Request too large for model `m` in organization `o` service tier `on_demand` on tokens per minute (TPM): "
                + "Limit \(limit), Requested \(requested), please reduce your message size and try again."
            return .init(status: 413, body: #"{"error":{"message":\#(quoted(message)),"type":"tokens","code":"rate_limit_exceeded"}}"#)
        }

        private var rooms: [Int?] { FakeCloud.requests.map { $0["max_completion_tokens"] as? Int } }
        private var efforts: [String?] { FakeCloud.requests.map { $0["reasoning_effort"] as? String } }

        /// 送った文章
        private var texts: [String] {
            FakeCloud.requests.map { request in
                let messages = request["messages"] as? [[String: Any]]
                return messages?.last?["content"] as? String ?? ""
            }
        }

        @Test func showsTextAsItArrives() async throws {
            let result = try await write(answer(thinking: "宿題を探す", "## 要点\n- 光"))
            #expect(result.text == "## 要点\n- 光")
            #expect(result.progress.contains(.thinking("宿題を探す", nil)) && result.progress.contains(.writing("##")))
            #expect(result.progress.last == .writing("## 要点\n- 光"))
            let request = try #require(FakeCloud.requests.first)
            #expect(request["stream"] as? Bool == true && request["include_reasoning"] as? Bool == true && efforts == ["medium"] && rooms == [8000])
        }

        /// 短い授業は、書くために空けておく長さを減らせば、一度で送れる
        @Test func leavesLessRoomForShortLessons() async throws {
            let result = try await write(tooLong(8000 + 4500), answer(thinking: "考える", "## 要点"))
            #expect(result.text == "## 要点" && rooms == [8000, 3500])
        }

        /// 無料の枠に収まらない授業は、分けて読ませてから書かせる
        @Test func readsLongLessonsInParts() async throws {
            let result = try await write(
                tooLong(8000 + 13_000), answer(thinking: "一", "- 前半の話 [00:30]"), answer(thinking: "二", "- 中ほどの話 [20:00]\n\n"),
                answer(thinking: "三", "- ★後半の話 [45:00]"), answer(thinking: "まとめる", "## 要点\n- 光"))
            #expect(result.text == "## 要点\n- 光")
            try #require(rooms == [8000, 2500, 2500, 2500, 8000])
            let sent = texts
            // どの行も、どれか 1 つに 1 回だけ入る
            for line in Groq.source.lines { #expect(sent[1...3].filter { $0.contains(line) }.count == 1) }
            #expect(sent[1].contains("文字起こし（3つに分けたうちの1つ目）:"))
            #expect(sent[4].contains("文字起こしから書き出したメモ:\n- 前半の話 [00:30]\n- 中ほどの話 [20:00]\n- ★後半の話 [45:00]\n"))
            #expect(sent[4].contains("## 要点"))

            // 分けて読んでいる間に考えたことと書き出したことも、続けて見せる
            let thoughts = result.progress.compactMap { step -> String? in
                if case .thinking(let text, _) = step { return text }
                return nil
            }
            let last = try #require(thoughts.last)
            for part in ["一", "- 前半の話 [00:30]", "二", "三", "- ★後半の話 [45:00]", "まとめる"] { #expect(last.contains(part), "\(part)") }
            #expect(result.progress.last == .writing("## 要点\n- 光"))
        }

        /// 1 分に送れる量を使い切ったら、戻るまで待つ
        @Test func waitsForTheLimit() async throws {
            let result = try await write(.init(status: 429, headers: ["retry-after": "1"], body: "{}"), answer(thinking: "考える", "## 要点"))
            #expect(result.text == "## 要点" && result.progress.contains(.waiting(2)) && result.progress.contains(.waiting(1)))
            #expect(await failure(.init(status: 429, headers: ["retry-after": "2100.5"], body: "{}")) == .quota(2100.5))
            let half = CloudFailure(service: "Groq", reason: .quota(2100.5)), long = CloudFailure(service: "Groq", reason: .quota(4000))
            #expect(half.localizedDescription == "Groq で使える量の上限に達しました。あと36分ほどで、また使えます。")
            #expect(long.localizedDescription.contains("あと1時間7分ほどで"))
        }

        /// ほかのアプリへ移っている間に通信を切られても、続きから進む
        @Test func asksAgainAfterLosingTheConnection() async throws {
            let result = try await write(.init(error: URLError(.networkConnectionLost)), answer(thinking: "考える", "## 要点"))
            #expect(result.text == "## 要点" && FakeCloud.requests.count == 2)
        }

        /// 考えるのに長さを使い切ったら、考える量を減らす。考えないモデルには、考える量を伝えない。
        @Test func adjustsThinking() async throws {
            let result = try await write(answer(thinking: "長い", "", end: "length"), answer(thinking: "短い", "## 要点"))
            #expect(result.text == "## 要点" && efforts == ["medium", "low"])

            let refusal = FakeCloud.Answer(status: 400, body: #"{"error":{"message":"`reasoning_effort` is not supported with this model"}}"#)
            #expect(try await write(refusal, answer(thinking: "", "## 要点")).text == "## 要点")
            #expect(efforts == ["medium", nil] && FakeCloud.requests[1]["include_reasoning"] == nil)
        }

        @Test func explainsFailures() async {
            #expect(await failure(.init(status: 401, body: "{}")) == .key)
            #expect(await failure(.init(status: 413, body: "{}")) == .server(413, ""))
            #expect(await failure(.init(body: event(#"{"error":{"message":"混んでいます"}}"#))) == .stopped("混んでいます"))
            #expect(await failure(.init(body: event(#"{"choices":[],"x_groq":{"error":"over_capacity"}}"#))) == .stopped("over_capacity"))
            #expect(await failure(.init(body: event(#"{"choices":[{"delta":{"content":"光"}}]}"#))) == .unfinished("接続が切れました"))
            let error = await #expect(throws: (any Error).self) { try await write(tooLong(8000 + 2000, limit: 500)) }
            #expect(error?.localizedDescription.contains("授業が長すぎて") == true)
        }
    }
}
