import Foundation

/// Google の Gemini API で議事録を作る。無料の枠でも使える。Google の規約で、使えるのは 18 歳以上。
enum GeminiWriter {
    /// いちばん新しい Flash のモデルを指す名前
    static let defaultModel = "gemini-flash-latest"
    static let service = "Gemini"
    static let base = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/")!

    private struct Request: Encodable {
        struct Part: Encodable { var text: String }
        struct Content: Encodable {
            var role: String?
            var parts: [Part]
        }
        struct Thinking: Encodable { var includeThoughts = true }
        struct Config: Encodable { var thinkingConfig = Thinking() }

        var systemInstruction: Content
        var contents: [Content]
        var generationConfig = Config()
    }

    /// 考えたことと書きかけの文章を、届くたびに progress に渡す
    static func generate(
        prompt: Prompt, model: String, key: String, base: URL = GeminiWriter.base, session: URLSession = .shared, interval: Double = CloudClient.interval,
        progress: (GenerationProgress) -> Void
    ) async throws -> String {
        let url = base.appending(path: "\(model):streamGenerateContent").appending(queryItems: [URLQueryItem(name: "alt", value: "sse")])
        let client = CloudClient(service: service, url: url, key: key, session: session, interval: interval, header: "x-goog-api-key", prefix: "")
        let request = Request(
            systemInstruction: Request.Content(role: nil, parts: [Request.Part(text: prompt.system)]),
            contents: [Request.Content(role: "user", parts: [Request.Part(text: prompt.user)])])
        do {
            let bytes = try await client.send(request)
            return try await client.read(bytes, as: Reply()) { progress($0.progress) }
        } catch let refusal as CloudClient.Refusal {
            // 間違った API キーは、400 か 403 で断られる
            if refusal.status == 403 || refusal.status == 400 && refusal.message.contains("API key") { throw client.failure(.key) }
            throw client.failure(refusal)
        }
    }

    /// 少しずつ届く返事。考えたことには thought が付いている。
    struct Reply: CloudReply {
        private struct Chunk: Decodable {
            struct Candidate: Decodable {
                struct Content: Decodable {
                    struct Part: Decodable {
                        var text: String?
                        var thought: Bool?
                    }
                    var parts: [Part]?
                }
                var content: Content?
                var finishReason: String?
            }
            var candidates: [Candidate]?
        }

        private(set) var thinking = ""
        private(set) var answer = ""
        private(set) var isFinished = false

        mutating func add(_ event: Data) throws {
            guard let chunk = try? JSONDecoder().decode(Chunk.self, from: event), let candidate = chunk.candidates?.first else { return }
            for part in candidate.content?.parts ?? [] {
                if part.thought == true { thinking += part.text ?? "" } else { answer += part.text ?? "" }
            }
            switch candidate.finishReason {
            case nil, "FINISH_REASON_UNSPECIFIED"?: break
            case "STOP"?: isFinished = true
            case let reason?: throw CloudFailure(service: GeminiWriter.service, reason: .unfinished(reason))
            }
        }
    }
}
