import Foundation
import Observation

/// GGUF モデルのダウンロードと保管
@MainActor @Observable
final class ModelStore {
    enum State: Equatable {
        case missing
        case downloading(Double)
        case verifying
        case ready
        case failed(String)
    }

    let model = LocalModel.standard
    private(set) var state = State.missing
    /// モデルが使えるようになった時に呼ぶ
    @ObservationIgnored var onReady: () -> Void = {}

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var session: URLSession?
    @ObservationIgnored private var resumeData: Data?

    init(data: URL) throws {
        var folder = data.appending(path: "Models", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // 取り直せるファイルなので、バックアップの容量を使わない
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        self.folder = folder
        guard LlamaRunner.isAvailable else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            state = .ready
        } else if FileManager.default.fileExists(atPath: received.path) {
            verify()
        } else {
            reconnect()
        }
    }

    var url: URL { folder.appending(path: model.file) }
    private var received: URL { folder.appending(path: "\(model.file).download") }

    // MARK: ダウンロード

    /// アプリを閉じている間も iPadOS が続きをダウンロードする
    private func makeSession() -> URLSession {
        if let session { return session }
        let configuration = URLSessionConfiguration.background(withIdentifier: "model-download")
        configuration.sessionSendsLaunchEvents = false
        let delegate = DownloadDelegate(destination: received) { [weak self] event in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(event) } }
        }
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        self.session = session
        return session
    }

    /// 前回のダウンロードが続いていれば、その状態を表示する
    private func reconnect() {
        let session = makeSession()
        Task {
            if let task = await session.allTasks.first, state == .missing { state = .downloading(task.progress.fractionCompleted) }
        }
    }

    func download() {
        let session = makeSession()
        state = .downloading(0)
        let task = resumeData.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: model.url)
        resumeData = nil
        task.countOfBytesClientExpectsToReceive = model.bytes
        task.resume()
    }

    func cancel() {
        let session = makeSession()
        Task {
            for task in await session.allTasks { task.cancel() }
            state = .missing
        }
    }

    func delete() throws {
        try FileManager.default.removeItem(at: url)
        state = .missing
    }

    private func handle(_ event: DownloadDelegate.Event) {
        switch event {
        case .progress(let bytes):
            state = .downloading(min(Double(bytes) / Double(model.bytes), 1))
        case .received:
            verify()
        case .failed(let error):
            let error = error as NSError
            if error.code == NSURLErrorCancelled { return }
            resumeData = error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            state = .failed(error.localizedDescription)
        }
    }

    private func verify() {
        state = .verifying
        let (model, received, url) = (model, received, url)
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try model.verify(received)
                    try FileManager.default.moveItem(at: received, to: url)
                }.value
                state = .ready
                onReady()
            } catch {
                try? FileManager.default.removeItem(at: received)
                state = .failed(error.localizedDescription)
            }
        }
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    enum Event: Sendable {
        case progress(Int64)
        case received
        case failed(any Error)
    }

    private let destination: URL
    private let onEvent: @Sendable (Event) -> Void

    init(destination: URL, onEvent: @escaping @Sendable (Event) -> Void) {
        self.destination = destination
        self.onEvent = onEvent
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        onEvent(.progress(totalBytesWritten))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // この関数を抜けると location は消えるので、ここで移す
        do {
            let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else { throw URLError(.badServerResponse) }
            if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
            try FileManager.default.moveItem(at: location, to: destination)
            onEvent(.received)
        } catch {
            onEvent(.failed(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error { onEvent(.failed(error)) }
    }
}
