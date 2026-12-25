import Foundation
import MinutesEngine

/// 外の AI に断られたか、書いている途中で失敗した
public struct CloudFailure: Guided, Equatable {
    public enum Reason: Equatable {
        case key
        /// 使える量の上限に達した。秒数は、また使えるようになるまでの時間（分からない時は nil）。
        case quota(Double?)
        case server(Int, String)
        /// 書いている途中で、AI の側で失敗した
        case stopped(String)
        case unfinished(String)
    }

    var service: String
    public var reason: Reason

    public var errorDescription: String? {
        switch reason {
        case .key: return "\(service) の API キーが正しくありません。"
        case .quota(let seconds):
            guard let seconds else { return "\(service) の利用上限か残高不足です。" }
            let minutes = max(1, Int((seconds / 60).rounded(.up)))
            let rest = minutes < 60 ? "\(minutes)分" : "\(minutes / 60)時間\(minutes % 60)分"
            return "\(service) で使える量の上限に達しました。あと\(rest)ほどで、また使えます。"
        case .server(let status, let message): return "\(service) のエラー（\(status)）: \(message)"
        case .stopped(let message): return "\(service) のエラー: \(message)"
        case .unfinished(let reason): return "\(service) の出力が途中で終わりました（\(reason)）。"
        }
    }

    public var step: NextStep? {
        switch reason {
        case .key: service == GroqWriter.service ? .groqKey : service == GeminiWriter.service ? .geminiKey : .openAIKey
        case .quota: .engine
        case .server, .stopped, .unfinished: .again
        }
    }
}

/// 少しずつ届く返事をつないだもの
public protocol CloudReply {
    /// 考えたこと
    public var thinking: String { get }
    /// 書いた文章
    public var answer: String { get }
    /// 最後まで届いた
    public var isFinished: Bool { get }
    /// 届いた 1 件を読む
    public mutating func add(_ event: Data) throws
}

extension CloudReply {
    public var progress: GenerationProgress { answer.isEmpty ? .thinking(thinking, nil) : .writing(answer) }
}

/// 外の AI に頼み、書けた所から受け取る
public struct CloudClient {
    /// 断られた理由
    public struct Refusal: Error {
        public var status: Int
        public var message: String
        /// 受け付けてもらえなかった項目
        var param: String?
        /// 頼み直せるようになるまでの秒数
        var wait: Double?
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable {
            var message: String?
            var param: String?
        }
        var error: Detail
    }

    /// 続けて届く間に、途中の様子を見せる間隔（秒）。画面を何度も描き直さないようにする。
    public static let interval = 0.2

    /// エラーに出す名前
    var service: String
    public var url: URL
    public var key: String
    public var session: URLSession
    public var interval: Double
    /// API キーを送る見出しと、キーの前に付ける言葉
    public var header = "Authorization"
    public var prefix = "Bearer "

    func send(_ body: some Encodable) async throws -> URLSession.AsyncBytes {
        var request = URLRequest(url: url, timeoutInterval: 600)
        request.httpMethod = "POST"
        request.setValue(prefix + key, forHTTPHeaderField: header)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode != 200 else { return bytes }
        let data = try await CloudClient.data(from: bytes), problem = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
        throw Refusal(
            status: response.statusCode, message: problem?.message ?? "", param: problem?.param,
            wait: response.value(forHTTPHeaderField: "retry-after").flatMap { Double($0) })
    }

    public static func data(from bytes: URLSession.AsyncBytes) async throws -> Data {
        var data = Data()
        for try await byte in bytes { data.append(byte) }
        return data
    }

    /// 書けた所から届く返事（Server-Sent Events）を最後まで読み、できあがった文章を返す
    public func read<Reply: CloudReply>(_ bytes: URLSession.AsyncBytes, as empty: Reply, show: (Reply) -> Void) async throws -> String {
        let mark = "data:".utf8
        var reply = empty, line = Data(), shown = Date.distantPast
        for try await byte in bytes {
            guard byte == ASCIIByte.lineFeed else {
                line.append(byte)
                continue
            }
            defer { line = Data() }
            guard line.starts(with: mark) else { continue }
            let old = reply
            try reply.add(line.dropFirst(mark.count))
            if reply.isFinished {
                show(reply)
                return reply.answer
            }
            // 考え終わったら、考えたことを最後まで見せてから、書き始める
            if old.answer.isEmpty, !reply.answer.isEmpty {
                show(old)
                shown = .distantPast
            }
            guard Date().timeIntervalSince(shown) >= interval else { continue }
            show(reply)
            shown = Date()
        }
        throw failure(.unfinished("接続が切れました"))
    }

    public func failure(_ reason: CloudFailure.Reason) -> CloudFailure { CloudFailure(service: service, reason: reason) }

    public func failure(_ refusal: Refusal) -> CloudFailure {
        switch refusal.status {
        case 401: failure(.key)
        case 429: failure(.quota(refusal.wait))
        default: failure(.server(refusal.status, refusal.message))
        }
    }
}
