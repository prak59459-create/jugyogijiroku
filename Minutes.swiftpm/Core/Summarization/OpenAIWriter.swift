import Foundation
import MinutesEngine

/// OpenAI の Responses API で議事録を作る
public enum OpenAIWriter {
    public static let defaultModel = "gpt-6-luna"

    private struct Request: Encodable {
        struct Reasoning: Encodable {
            var effort = "medium"
            /// 考えたことの要約も送ってもらう。考えたことそのものは、OpenAI が出していない。
            var summary: String? = "auto"
        }
        var model: String
        var instructions: String
        var input: String
        var reasoning = Reasoning()
        /// 書けた所から順に送ってもらう
        var stream = true
        /// サーバーに会話を残さない
        var store = false
    }

    private struct Incomplete: Decodable { var reason: String? }

    private struct Response: Decodable {
        struct Item: Decodable {
            struct Part: Decodable {
                var type: String
                var text: String?
            }
            var type: String
            var content: [Part]?
        }
        var output: [Item]
        var incomplete_details: Incomplete?
    }

    /// 考えたことと書きかけの文章を、届くたびに progress に渡す
    public static func generate(
        prompt: Prompt, model: String, key: String, session: URLSession = .shared, interval: Double = CloudClient.interval,
        progress: (GenerationProgress) -> Void
    ) async throws -> String {
        let url = URL(string: "https://api.openai.com/v1/responses")!
        let client = CloudClient(service: service, url: url, key: key, session: session, interval: interval)
        var request = Request(model: model, instructions: prompt.system, input: prompt.user)
        while true {
            do {
                let bytes = try await client.send(request)
                if request.stream { return try await client.read(bytes, as: Reply()) { progress($0.progress) } }
                return try text(from: await CloudClient.data(from: bytes))
            } catch let refusal as CloudClient.Refusal {
                // 本人確認をしていない組織には、考えたことや書きかけの文章を送らないことがある。その時は、それなしで頼み直す。
                if refusal.status == 400, refusal.param == "reasoning.summary", request.reasoning.summary != nil {
                    request.reasoning.summary = nil
                } else if refusal.status == 400, refusal.param == "stream", request.stream {
                    request.stream = false
                } else {
                    throw client.failure(refusal)
                }
            }
        }
    }

    private static let service = "OpenAI"

    private static func failure(_ reason: CloudFailure.Reason) -> CloudFailure { CloudFailure(service: service, reason: reason) }

    public static func text(from data: Data) throws -> String {
        let response = try JSONDecoder().decode(Response.self, from: data)
        if let reason = response.incomplete_details?.reason { throw failure(.unfinished(reason)) }
        let parts = response.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
        return parts.filter { $0.type == "output_text" }.compactMap(\.text).joined()
    }

    private struct Reply: CloudReply {
        private struct Event: Decodable {
            struct Problem: Decodable { var message: String? }
            struct Ending: Decodable {
                var incomplete_details: Incomplete?
                var error: Problem?
            }
            var type: String
            var delta: String?
            var message: String?
            var response: Ending?
        }

        private(set) var thinking = ""
        private(set) var answer = ""
        private(set) var isFinished = false

        mutating func add(_ event: Data) throws {
            guard let event = try? JSONDecoder().decode(Event.self, from: event) else { return }
            switch event.type {
            case "response.reasoning_summary_text.delta": thinking += event.delta ?? ""
            case "response.reasoning_summary_part.added": if !thinking.isEmpty { thinking += "\n\n" }
            case "response.output_text.delta": answer += event.delta ?? ""
            case "response.completed": isFinished = true
            case "response.incomplete": throw failure(.unfinished(event.response?.incomplete_details?.reason ?? ""))
            case "response.failed": throw failure(.stopped(event.response?.error?.message ?? ""))
            case "error": throw failure(.stopped(event.message ?? ""))
            default: break
            }
        }
    }
}
