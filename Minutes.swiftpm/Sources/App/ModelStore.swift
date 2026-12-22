import Foundation
import Observation

/// 端末内の AI のモデルを、ダウンロードして使える形に変える。
/// アプリを離れると止まるが、途中までの分は残り、戻ると続きから進む。
@MainActor @Observable
final class ModelStore {
    enum State: Equatable {
        case missing
        case downloading(Double)
        case verifying
        case converting(Double)
        case ready
        case failed(String)
    }

    enum Failure: LocalizedError {
        case noSpace

        var errorDescription: String? { "空き容量が足りません。3GB 以上あけてください。" }
    }

    let model = LocalModel.standard
    private(set) var state = State.missing
    /// モデルが使えるようになった時に呼ぶ
    @ObservationIgnored var onReady: () -> Void = {}

    /// 使える形に変えたモデルのフォルダ
    let folder: URL
    /// ダウンロードした GGUF。変え終わったら消す。
    @ObservationIgnored private let source: URL
    @ObservationIgnored private var task: Task<Void, Never>?

    init(data: URL) throws {
        var root = data.appending(path: "Models", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // 取り直せるファイルなので、バックアップの容量を使わない
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        source = root.appending(path: LocalModel.standard.file)
        folder = source.deletingPathExtension()
        if LocalModel.isConverted(folder) { state = .ready }
    }

    /// 途中で止まっていたら、続きから進める
    func becameActive() {
        if state != .ready, exists(source) || exists(ResumableDownload.partial(of: source)) { install() }
    }

    func install() {
        guard task == nil else { return }
        KeepAwake.set(.model, true)
        task = Task {
            do {
                try await download()
                try await verify()
                try await convert()
                state = .ready
            } catch is CancellationError {
                state = LocalModel.isConverted(folder) ? .ready : .missing
            } catch {
                state = .failed(error.localizedDescription)
            }
            task = nil
            KeepAwake.set(.model, false)
            if state == .ready { onReady() }
        }
    }

    /// やめて、途中までの分も消す
    func cancel() {
        task?.cancel()
        for file in [source, ResumableDownload.partial(of: source)] where exists(file) { try? FileManager.default.removeItem(at: file) }
    }

    func delete() throws {
        try FileManager.default.removeItem(at: folder)
        state = .missing
    }

    /// 保存先から folder に戻した時に呼ぶ
    func restored() {
        guard state != .ready, LocalModel.isConverted(folder) else { return }
        // ダウンロードの途中なら、もう要らない
        cancel()
        state = .ready
        onReady()
    }

    // MARK: 手順

    private func download() async throws {
        guard !exists(source) else { return }
        let done = ResumableDownload.size(of: ResumableDownload.partial(of: source))
        state = .downloading(Double(done) / Double(model.bytes))
        // 残りのダウンロードと、使える形に変えたもの（GGUF より 1 割ほど大きい）が入るか
        guard Storage.free > (model.bytes - done) + model.bytes / 10 * 12 + 300_000_000 else { throw Failure.noSpace }
        try await ResumableDownload.run(from: model.url, to: source, bytes: model.bytes) { [weak self] bytes in
            Task { @MainActor [weak self] in self?.show(downloaded: bytes) }
        }
    }

    private func show(downloaded bytes: Int64) {
        if case .downloading = state { state = .downloading(Double(bytes) / Double(model.bytes)) }
    }

    private func verify() async throws {
        state = .verifying
        let (model, source) = (self.model, self.source)
        do {
            try await run { try model.verify(source) }
        } catch let error as LocalModel.Failure {
            // 壊れているので、次は最初から取り直す
            try? FileManager.default.removeItem(at: source)
            throw error
        }
    }

    private func convert() async throws {
        state = .converting(0)
        let (source, folder) = (self.source, self.folder)
        try await run { [weak self] in
            var last = 0
            try LocalModel.convert(source, to: folder) { ratio in
                let percent = Int(ratio * 100)
                guard percent > last else { return }
                last = percent
                Task { @MainActor [weak self] in self?.show(converted: ratio) }
            }
        }
        try? FileManager.default.removeItem(at: source)
    }

    private func show(converted ratio: Double) {
        if case .converting = state { state = .converting(ratio) }
    }

    /// 時間のかかる処理を、画面を止めずに行う
    private func run(_ work: @escaping @Sendable () throws -> Void) async throws {
        let task = Task.detached(priority: .userInitiated) { try work() }
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func exists(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }
}

enum Storage {
    /// 空き容量（バイト）
    static var free: Int64 {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? .max
    }
}
