import Foundation

/// Groq で議事録を作る。無料の枠は 1 分に送れる長さが短いので、長い授業は分けて読ませる。
struct GroqWriter {
    static let defaultModel = "openai/gpt-oss-120b"

    /// 考えて書くために空けておくトークン数。Groq は、送る文章の長さにこれを足した数が、上限を超えるかどうかを見る。
    private enum Room {
        static let writing = 8000
        /// これより少ないと、議事録を書ききれない
        static let least = 3000
        /// 分けた 1 つを読んで書き出す時
        static let reading = 2500
    }

    /// 1 分に送れる長さを超えている
    private struct TooLong: LocalizedError {
        /// 1 分に送れるトークン数
        var limit: Int
        /// 送ろうとした文章のトークン数
        var length: Int

        var errorDescription: String? { "授業が長すぎて、\(Reply.service) に1分で送れる長さに収まりませんでした。" }
    }

    private let model: String
    private let client: CloudClient
    private let progress: @Sendable (GenerationProgress) -> Void

    init(
        model: String, key: String, session: URLSession = .shared, interval: Double = CloudClient.interval,
        progress: @escaping @Sendable (GenerationProgress) -> Void
    ) {
        self.model = model
        self.progress = progress
        let url = URL(string: "https://api.groq.com/openai/v1/chat/completions")!
        client = CloudClient(service: Reply.service, url: url, key: key, session: session, interval: interval)
    }

    /// 考えたことと書きかけの文章を、届くたびに progress に渡す
    func write(_ source: MinutesSource) async throws -> String {
        var source = source
        // 分けて読ませた時に、考えたことと書き出したこと
        var notes = ""
        var rounds = 0
        while true {
            let prompt = PromptBuilder.build(source)
            do {
                return try await ask(prompt, room: Room.writing, least: Room.least) { reply in
                    progress(reply.answer.isEmpty ? .thinking(notes + reply.thinking, nil) : reply.progress)
                }
            } catch let error as TooLong {
                var empty = source
                empty.lines = []
                /// room を空けて送れる字数。1 トークンあたりの字数は、断られた文章と同じとみて、少なめに見積もる。
                func space(leaving room: Int, share: Double) -> Int {
                    Int(Double(error.limit - room) * share * Double(prompt.count) / Double(error.length))
                }
                let part = space(leaving: Room.reading, share: 0.9) - PromptBuilder.extract(empty, length: 0).count
                // 書き出したものを合わせても、議事録を書くための余りが残る長さ
                let total = space(leaving: Room.least, share: 0.8) - PromptBuilder.build(empty).count
                rounds += 1
                guard part > 0, total > 0, rounds < 3 else { throw error }
                source.lines = try await extract(source.split(within: part), length: total, &notes)
                source.title = "文字起こしから書き出したメモ"
            }
        }
    }

    /// 分けた文字起こしを順に読ませて、書き出させた行を集める
    private func extract(_ parts: [MinutesSource], length: Int, _ notes: inout String) async throws -> [String] {
        var lines: [String] = []
        for (index, part) in parts.enumerated() {
            var latest = ""
            let before = notes + "**文字起こしの \(index + 1)/\(parts.count) を読む**\n"
            let prompt = PromptBuilder.extract(part, length: length / parts.count)
            let text = try await ask(prompt, room: Room.reading, least: Room.reading / 2) { reply in
                latest = before + reply.thinking + "\n\n" + reply.answer
                progress(.thinking(latest, Double(index) / Double(parts.count + 1)))
            }
            notes = latest + "\n\n"
            lines += text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        }
        return lines
    }

    // MARK: 頼む

    private struct Request: Encodable {
        struct Message: Encodable {
            var role: String
            var content: String
        }
        var model: String
        var messages: [Message]
        var max_completion_tokens: Int
        var temperature = 0.5
        /// 考えないモデルでは、この 2 つは nil にする
        var reasoning_effort: String? = "medium"
        var include_reasoning: Bool? = true
        /// 書けた所から順に送ってもらう
        var stream = true
    }

    /// 頼んで、できあがった文章を返す。長すぎて断られたら、空けておく長さを least まで減らして頼み直す。
    private func ask(_ prompt: Prompt, room: Int, least: Int, show: (Reply) -> Void) async throws -> String {
        var request = Request(
            model: model, messages: [.init(role: "system", content: prompt.system), .init(role: "user", content: prompt.user)],
            max_completion_tokens: room)
        // 混んでいる時と通信が切れた時に、頼み直せる回数
        var retries = 3
        while true {
            do {
                return try await client.read(client.send(request), as: Reply(), show: show)
            } catch let refusal as CloudClient.Refusal {
                switch refusal.status {
                case 413:
                    guard let match = refusal.message.firstMatch(of: #/Limit ([0-9]+), Requested ([0-9]+)/#),
                          let limit = Int(match.1), let requested = Int(match.2) else { throw client.failure(refusal) }
                    let length = requested - request.max_completion_tokens
                    guard (least..<request.max_completion_tokens).contains(limit - length) else {
                        throw TooLong(limit: limit, length: max(length, 1))
                    }
                    request.max_completion_tokens = limit - length
                case 429:
                    // 1 日の枠を使い切った時は、とても長くなる
                    guard let wait = refusal.wait, wait <= 600 else { throw client.failure(refusal) }
                    try await pause(wait)
                case 400 where refusal.message.contains("reasoning") && request.reasoning_effort != nil:
                    (request.reasoning_effort, request.include_reasoning) = (nil, nil)
                case 500... where retries > 0:
                    retries -= 1
                    try await pause(10)
                default:
                    throw client.failure(refusal)
                }
            } catch let error as URLError where retries > 0 && error.code != .cancelled {
                // ほかのアプリへ移っている間に、通信を切られることがある
                retries -= 1
                try await pause(2)
            } catch let failure as CloudFailure where failure == Reply.cut && request.reasoning_effort == "medium" {
                // 考えるのに長さを使いすぎた
                request.reasoning_effort = "low"
            }
        }
    }

    /// 残りの秒数を見せながら待つ
    private func pause(_ seconds: Double) async throws {
        let end = Date(timeIntervalSinceNow: seconds + 0.5)
        while case let rest = end.timeIntervalSinceNow, rest > 0 {
            progress(.waiting(Int(rest.rounded(.up))))
            try await Task.sleep(for: .seconds(min(rest, 1)))
        }
    }

    private struct Reply: CloudReply {
        private struct Chunk: Decodable {
            struct Choice: Decodable {
                struct Delta: Decodable {
                    var content: String?
                    var reasoning: String?
                }
                var delta: Delta?
                var finish_reason: String?
            }
            struct Problem: Decodable { var message: String? }
            struct Note: Decodable { var error: String? }
            var choices: [Choice]?
            var error: Problem?
            var x_groq: Note?
        }

        static let service = "Groq"
        /// 空けておいた長さを使い切った
        static let cut = CloudFailure(service: service, reason: .unfinished("長すぎます"))

        private(set) var thinking = ""
        private(set) var answer = ""
        private(set) var isFinished = false

        mutating func add(_ event: Data) throws {
            if String(decoding: event, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "[DONE]" { return isFinished = true }
            guard let chunk = try? JSONDecoder().decode(Chunk.self, from: event) else { return }
            if let message = chunk.error?.message ?? chunk.x_groq?.error { throw CloudFailure(service: Reply.service, reason: .stopped(message)) }
            guard let choice = chunk.choices?.first else { return }
            thinking += choice.delta?.reasoning ?? ""
            answer += choice.delta?.content ?? ""
            if choice.finish_reason == "length" { throw Reply.cut }
            isFinished = choice.finish_reason != nil
        }
    }
}
