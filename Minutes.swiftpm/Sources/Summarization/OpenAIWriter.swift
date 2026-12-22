import Foundation

/// OpenAI の API で議事録を作る。利用者自身のキーを使い、名前は伏せた文章だけを送る。
enum OpenAIWriter {
    static let defaultModel = "gpt-6-luna"

    enum Failure: LocalizedError {
        case key
        case quota
        case server(Int, String)
        case unfinished(String)

        var errorDescription: String? {
            switch self {
            case .key: "OpenAI の API キーが正しくありません。"
            case .quota: "OpenAI の利用上限か残高不足です。"
            case .server(let status, let message): "OpenAI のエラー（\(status)）: \(message)"
            case .unfinished(let reason): "OpenAI の出力が途中で終わりました（\(reason)）。"
            }
        }
    }

    private struct Request: Encodable {
        struct Reasoning: Encodable { var effort = "medium" }
        var model: String
        var instructions: String
        var input: String
        var reasoning = Reasoning()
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
        struct Incomplete: Decodable { var reason: String? }
        var output: [Item]
        var incomplete_details: Incomplete?
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable { var message: String }
        var error: Detail
    }

    static func generate(prompt: Prompt, model: String, key: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!, timeoutInterval: 600)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Request(model: model, instructions: prompt.system, input: prompt.user))
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            switch status {
            case 401: throw Failure.key
            case 429: throw Failure.quota
            default: throw Failure.server(status, (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error.message ?? "")
            }
        }
        return try text(from: data)
    }

    static func text(from data: Data) throws -> String {
        let response = try JSONDecoder().decode(Response.self, from: data)
        if let reason = response.incomplete_details?.reason { throw Failure.unfinished(reason) }
        return response.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
            .filter { $0.type == "output_text" }.compactMap(\.text).joined()
    }
}
