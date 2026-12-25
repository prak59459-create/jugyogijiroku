import Foundation

/// 大きなファイルのダウンロード。途中までの分をファイルに残し、次は続きから取る。
public final class ResumableDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    /// 途中までの分
    public static func partial(of destination: URL) -> URL { destination.appendingPathExtension("part") }

    public static func size(of file: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// bytes は全体の大きさ。progress には、取れた分のバイト数を渡す。
    /// アプリを離れると iPadOS が通信を切るので、切れた時は続きから取り直す。
    public static func run(
        from url: URL, to destination: URL, bytes: Int64, configuration: URLSessionConfiguration = .default,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        let partial = partial(of: destination)
        // 続けて、少しも進まなかった回数
        var failures = 0
        while size(of: partial) != bytes {
            try Task.checkCancellation()
            if size(of: partial) > bytes { try FileManager.default.removeItem(at: partial) }
            let start = size(of: partial)
            var request = URLRequest(url: url)
            if start > 0 { request.setValue("bytes=\(start)-", forHTTPHeaderField: "Range") }
            do {
                try await ResumableDownload(partial: partial, start: start, bytes: bytes, progress: progress).run(request, configuration)
                // 最後まで受け取ったのに大きさが違うなら、別のものが届いている
                guard size(of: partial) == bytes else {
                    try FileManager.default.removeItem(at: partial)
                    throw URLError(.badServerResponse)
                }
            } catch let error as URLError where error.code != .badServerResponse {
                failures = size(of: partial) > start ? 0 : failures + 1
                guard failures < 5 else { throw error }
                try await Task.sleep(for: .seconds(1 << failures))
            }
        }
        try FileManager.default.moveItem(at: partial, to: destination)
    }

    private let partial: URL
    private let bytes: Int64
    private let progress: @Sendable (Int64) -> Void
    // ここから handle まで、通信の結果を受け取るキューだけが使う
    private var written: Int64
    private var reported = Date.distantPast
    private var failure: (any Error)?
    private var handle: FileHandle?

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, any Error>?
    private var outcome: Result<Void, any Error>?

    private init(partial: URL, start: Int64, bytes: Int64, progress: @escaping @Sendable (Int64) -> Void) {
        self.partial = partial
        self.bytes = bytes
        self.progress = progress
        written = start
    }

    private func run(_ request: URLRequest, _ configuration: URLSessionConfiguration) async throws {
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForRequest = 60
        configuration.urlCache = nil
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let finished = lock.withLock {
                    if outcome == nil { self.continuation = continuation }
                    return outcome
                }
                if let finished { continuation.resume(with: finished) } else { task.resume() }
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func finish(_ result: Result<Void, any Error>) {
        let waiting = lock.withLock {
            outcome = result
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(with: result)
    }

    // MARK: 通信の結果

    public func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        do {
            switch (response as? HTTPURLResponse)?.statusCode {
            case 206:
                break
            case 200:
                // 続きからは取れなかったので、最初から取る
                written = 0
            case 416:
                // 残っていた分が使えない
                try FileManager.default.removeItem(at: partial)
                throw URLError(.cannotDecodeRawData)
            default:
                throw URLError(.badServerResponse)
            }
            // Wi-Fi のログイン画面など、大きさの違うものは受け取らない
            guard response.expectedContentLength < 0 || response.expectedContentLength == bytes - written else { throw URLError(.badServerResponse) }
            if written == 0 { try Data().write(to: partial) }
            let handle = try FileHandle(forWritingTo: partial)
            try handle.seekToEnd()
            self.handle = handle
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let handle, failure == nil else { return }
        do {
            try handle.write(contentsOf: data)
            written += Int64(data.count)
            if Date().timeIntervalSince(reported) > 0.2 {
                reported = Date()
                progress(written)
            }
        } catch {
            failure = error
            dataTask.cancel()
        }
    }

    /// 配信元へ移される時も、続きの位置を伝える
    public func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        var request = request
        if let range = task.originalRequest?.value(forHTTPHeaderField: "Range") { request.setValue(range, forHTTPHeaderField: "Range") }
        completionHandler(request)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        try? handle?.close()
        handle = nil
        if let failure {
            finish(.failure(failure))
        } else if let error {
            finish(.failure((error as? URLError)?.code == .cancelled ? CancellationError() : error))
        } else {
            finish(.success(()))
        }
    }
}
