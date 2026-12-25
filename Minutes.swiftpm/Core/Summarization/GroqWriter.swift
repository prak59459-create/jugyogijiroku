import Foundation
import MinutesEngine

/// Groq で議事録を作る。無料の枠は 1 分に送れる長さが短いので、長い授業は分けて読ませる。
public struct GroqWriter {
    public static let defaultModel = "openai/gpt-oss-120b"
    static let service = "Groq"

    /// 考えて書くためのトークン数
    private enum Room {
        static let most = 8000
        /// よく考えてから書くのに要る長さ
        static let thinking = 3500
        /// 考える量を減らして書くのに要る長さ。減らすと、授業にないことを書きやすい。
        static let writing = 2500
    }

    /// 初めに置く。標準のモデルは、初めに言っておかないと英語で考える。
    private static let language = """
        # 言語
        考える過程（analysis チャンネル）も、最初の1文字から最後まで日本語で書く。英語は使わない。
        Analysis channel language: Japanese only.
        """

    /// 議事録を書かせる時は、落とすと困るものを先に探させる
    private static let check = """
        # 考え方
        書き始める前に、最後まで読み、次のことを時刻と一緒に漏れなく書き出す。
        1. 宿題と期限（ページ、語句、回数も、先生が言ったとおりに）
        2. 次回の内容と持ち物
        3. 生徒が先生に聞いたことすべてと、先生の答え
        4. 「★」が付いた発言と、特に大事なこと
        """

    /// 決まりの終わりに足す。初めに置くと、守らずに数式を LaTeX で書くことがある。
    private static let rules = #"""
        - 数式に LaTeX（\( \) や \frac など）を使わない。分数は 3/2、増加量は Δy のように書く。
        - 表を使わない。
        """#

    /// 議事録を書かせる時に、さらに足す
    private static let facts = """
        - 言葉とその意味は「- 言葉: 意味」と書く。意味は、先生が説明したとおりに書く。
        - AIの補足には、教科書や辞書で確かめられることだけを書く。
        """

    /// 1 分に送れる長さを超えている
    private struct TooLong: Guided {
        /// 1 分に送れるトークン数
        var limit: Int
        /// 送ろうとした文章のトークン数
        var length: Int

        var errorDescription: String? { "授業が長すぎて、\(GroqWriter.service) に1分で送れる長さに収まりませんでした。" }
        var step: NextStep? { .engine }
    }

    private let model: String
    private let client: CloudClient
    private let saved: URL?
    private let progress: @Sendable (GenerationProgress) -> Void

    /// saved には、分けて読ませた返事を書いていき、同じ頼みの前の返事があれば、もう送らずにそれを使う。
    public init(
        model: String, key: String, session: URLSession = .shared, interval: Double = CloudClient.interval, saved: URL? = nil,
        progress: @escaping @Sendable (GenerationProgress) -> Void
    ) {
        self.model = model
        self.saved = saved
        self.progress = progress
        let url = URL(string: "https://api.groq.com/openai/v1/chat/completions")!
        client = CloudClient(service: GroqWriter.service, url: url, key: key, session: session, interval: interval)
    }

    /// 考えたことと書きかけの文章を、届くたびに progress に渡す
    public func write(_ source: MinutesSource) async throws -> String {
        var source = source
        // 分けて読ませた時に、考えたことと書き出したこと
        var notes = ""
        var rounds = 0
        while true {
            let prompt = writing(source)
            do {
                return try await ask(prompt, least: rounds == 0 ? Room.thinking : Room.writing) { reply in
                    progress(reply.answer.isEmpty ? .thinking(notes + reply.thinking, nil) : reply.progress)
                }
            } catch let error as TooLong {
                var empty = source
                empty.lines = []
                /// 考えて書くために room を空けて送れる字数。1 トークンあたりの字数は、断られた文章と同じとみる。
                func space(leaving room: Int) -> Int {
                    Int(Double(error.limit - room) * Double(prompt.count) / Double(error.length))
                }
                let part = space(leaving: Room.thinking + 800) - reading(empty, length: 0).count
                // 書き出したものが、頼んだ長さより長くなった時は、考える量を減らして書かせる
                let total = space(leaving: Room.thinking) - writing(empty).count
                rounds += 1
                guard part > 0, total > 0, rounds < 3 else { throw error }
                source.lines = try await extract(source.split(within: part), length: total, &notes)
                source.title = "文字起こしから書き出したメモ"
            }
        }
    }

    /// 議事録ではない、短い頼みごと
    public func answer(_ prompt: Prompt) async throws -> String {
        let prompt = Prompt(system: "\(GroqWriter.language)\n\n# 仕事\n\(prompt.system)\n\(GroqWriter.rules)", user: prompt.user)
        return try await ask(prompt, least: Room.writing) { progress($0.progress) }
    }

    /// 分けた文字起こしを順に読ませて、書き出させた行を集める
    private func extract(_ parts: [MinutesSource], length: Int, _ notes: inout String) async throws -> [String] {
        var lines: [String] = []
        // 頼んだ文章の目印ごとの、これまでの返事
        var answers = saved.flatMap { try? JSONFile.read([String: String].self, at: $0) } ?? [:]
        for (index, part) in parts.enumerated() {
            let prompt = reading(part, length: length / parts.count), key = Fingerprint.of(model + prompt.system + prompt.user)
            let before = notes + "**文字起こしの \(index + 1)/\(parts.count) を読む**\n"
            var latest = before + (answers[key] ?? "")
            let text: String
            if let answer = answers[key] {
                text = answer
            } else {
                text = try await ask(prompt, least: Room.writing) { reply in
                    latest = before + reply.thinking + "\n\n" + reply.answer
                    progress(.thinking(latest, Double(index) / Double(parts.count + 1)))
                }
                answers[key] = text
                if let saved { try? JSONFile.write(answers, to: saved) }
            }
            notes = latest + "\n\n"
            // 宿題などにも「★」を付けることがある。印は要点に入れる目印なので、元の行に付いている時だけ残す。
            let stars = part.lines.filter { $0.contains("★") }.compactMap { line in
                line.firstMatch(of: #/\[[0-9:]+\]/#).map { String($0.output) }
            }
            for line in text.components(separatedBy: "\n") where !line.trimmingCharacters(in: .whitespaces).isEmpty {
                let isMarked = stars.contains { line.contains($0) }
                lines.append(isMarked ? line : line.replacingOccurrences(of: "★", with: ""))
            }
        }
        return lines
    }

    private func writing(_ source: MinutesSource) -> Prompt {
        var prompt = PromptBuilder.build(source)
        let task = "# 仕事\n\(prompt.system)\n\(GroqWriter.rules)\n\(GroqWriter.facts)"
        prompt.system = [GroqWriter.language, GroqWriter.check, task].joined(separator: "\n\n")
        return prompt
    }

    private func reading(_ source: MinutesSource, length: Int) -> Prompt {
        var prompt = PromptBuilder.extract(source, length: length)
        prompt.system = "\(GroqWriter.language)\n\n# 仕事\n\(prompt.system)\n\(GroqWriter.rules)"
        return prompt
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

    /// およそのトークン数。標準のモデルは、日本語の 1 字を 0.8、英語の 1 字を 0.3 ほどに数えるので、少し多めに見積もる。
    public static func tokens(in prompt: Prompt) -> Int {
        let letters = (prompt.system + prompt.user).unicodeScalars
        let plain = letters.filter(\.isASCII).count
        return 100 + (letters.count - plain) * 9 / 10 + plain * 4 / 10
    }

    /// 頼んで、できあがった文章を返す。長すぎて断られたら、考えて書くためのトークン数を least まで減らして頼み直す。
    private func ask(_ prompt: Prompt, least: Int, show: (Reply) -> Void) async throws -> String {
        var request = Request(
            model: model, messages: [.init(role: "system", content: prompt.system), .init(role: "user", content: prompt.user)],
            max_completion_tokens: Room.most)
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
                    // requested は、送った文章に、書く長さの見込みを足した数。見込みは、前の返事と同じ長さか、
                    // max_completion_tokens の短い方なので、文章だけの長さは分からない。
                    let length = min(max(requested - request.max_completion_tokens, GroqWriter.tokens(in: prompt)), requested)
                    // 見積もりが少し外れても、何度も断られないように、大きく減らす
                    let room = min(limit - length, request.max_completion_tokens - 500)
                    guard room >= least else { throw TooLong(limit: limit, length: length) }
                    request.max_completion_tokens = room
                    if room < Room.thinking, request.reasoning_effort != nil { request.reasoning_effort = "low" }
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

        /// 空けておいた長さを使い切った
        static let cut = CloudFailure(service: GroqWriter.service, reason: .unfinished("長すぎます"))

        private(set) var thinking = ""
        private(set) var answer = ""
        private(set) var isFinished = false

        mutating func add(_ event: Data) throws {
            if String(decoding: event, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "[DONE]" { return isFinished = true }
            guard let chunk = try? JSONDecoder().decode(Chunk.self, from: event) else { return }
            if let message = chunk.error?.message ?? chunk.x_groq?.error { throw CloudFailure(service: GroqWriter.service, reason: .stopped(message)) }
            guard let choice = chunk.choices?.first else { return }
            thinking += choice.delta?.reasoning ?? ""
            answer += choice.delta?.content ?? ""
            if choice.finish_reason == "length" { throw Reply.cut }
            isFinished = choice.finish_reason != nil
        }
    }
}
