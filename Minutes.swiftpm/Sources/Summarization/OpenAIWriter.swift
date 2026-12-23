import Foundation

/// OpenAI の API で議事録を作る。利用者自身のキーを使い、名前は伏せた文章だけを送る。
enum OpenAIWriter {
    static let defaultModel = "gpt-6-luna"

    enum Failure: LocalizedError, Equatable {
        case key
        case quota
        case server(Int, String)
        /// 書いている途中で、OpenAI の側で失敗した
        case stopped(String)
        case unfinished(String)

        var errorDescription: String? {
            switch self {
            case .key: "OpenAI の API キーが正しくありません。"
            case .quota: "OpenAI の利用上限か残高不足です。"
            case .server(let status, let message): "OpenAI のエラー（\(status)）: \(message)"
            case .stopped(let message): "OpenAI のエラー: \(message)"
            case .unfinished(let reason): "OpenAI の出力が途中で終わりました（\(reason)）。"
            }
        }
    }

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

    private struct Incomplete: Decodable { var reason: String? }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable {
            var message: String
            var param: String?
        }
        var error: Detail
    }

    /// 考えたことと書きかけの文章を、届くたびに progress に渡す
    static func generate(
        prompt: Prompt, model: String, key: String, session: URLSession = .shared, progress: @escaping @Sendable (GenerationProgress) -> Void
    ) async throws -> String {
        var body = Request(model: model, instructions: prompt.system, input: prompt.user)
        while true {
            var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!, timeoutInterval: 600)
            request.httpMethod = "POST"
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
            let (bytes, response) = try await session.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200, body.stream { return try await read(bytes, progress) }
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            if status == 200 { return try text(from: data) }
            let problem = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
            // 本人確認をしていない組織には、考えたことや書きかけの文章を送らないことがある。その時は、それなしで頼み直す。
            if status == 400, problem?.param == "reasoning.summary", body.reasoning.summary != nil {
                body.reasoning.summary = nil
            } else if status == 400, problem?.param == "stream", body.stream {
                body.stream = false
            } else {
                switch status {
                case 401: throw Failure.key
                case 429: throw Failure.quota
                default: throw Failure.server(status, problem?.message ?? "")
                }
            }
        }
    }

    static func text(from data: Data) throws -> String {
        let response = try JSONDecoder().decode(Response.self, from: data)
        if let reason = response.incomplete_details?.reason { throw Failure.unfinished(reason) }
        return response.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
            .filter { $0.type == "output_text" }.compactMap(\.text).joined()
    }

    // MARK: 書けた所から読む

    private static func read(_ bytes: URLSession.AsyncBytes, _ progress: (GenerationProgress) -> Void) async throws -> String {
        let mark = "data:".utf8
        var draft = Draft(), line = Data(), shown = Date.distantPast
        for try await byte in bytes {
            guard byte == ASCIIByte.lineFeed else {
                line.append(byte)
                continue
            }
            defer { line = Data() }
            guard line.starts(with: mark) else { continue }
            let isPart = try draft.add(line.dropFirst(mark.count))
            if draft.isFinished { return draft.answer }
            // 続けて届く間は、画面を変えるのを 1 秒に 5 回までにする
            guard let latest = draft.progress, !isPart || Date().timeIntervalSince(shown) >= 0.2 else { continue }
            progress(latest)
            shown = Date()
        }
        throw Failure.unfinished("接続が切れました")
    }

    /// 少しずつ届く文章をつないだもの
    struct Draft {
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
        /// 最後まで届いた
        private(set) var isFinished = false

        var progress: GenerationProgress? {
            if !answer.isEmpty { return .writing(answer) }
            return thinking.isEmpty ? nil : .thinking(thinking, nil)
        }

        /// 届いた 1 件を読む。文章の続きだったら true を返す。
        mutating func add(_ data: Data) throws -> Bool {
            guard let event = try? JSONDecoder().decode(Event.self, from: data) else { return false }
            switch event.type {
            case "response.reasoning_summary_text.delta":
                thinking += event.delta ?? ""
                return true
            case "response.output_text.delta":
                answer += event.delta ?? ""
                return true
            case "response.reasoning_summary_part.added":
                if !thinking.isEmpty { thinking += "\n\n" }
            case "response.completed":
                isFinished = true
            case "response.incomplete":
                throw Failure.unfinished(event.response?.incomplete_details?.reason ?? "")
            case "response.failed":
                throw Failure.stopped(event.response?.error?.message ?? "")
            case "error":
                throw Failure.stopped(event.message ?? "")
            default:
                break
            }
            return false
        }
    }
}
