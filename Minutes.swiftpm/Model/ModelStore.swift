import Foundation
import MinutesCore
import MinutesEngine
import Observation

/// 端末内の AI のモデルを、ダウンロードして使える形に変える。
/// アプリを離れると止まるが、途中までの分は残り、戻ると続きから進む。
@MainActor @Observable
public final class ModelStore {
    public enum State: Equatable {
        case missing
        case downloading(Double)
        case verifying
        case converting(Double)
        case ready
        case failed(String)
    }

    enum Failure: Guided {
        /// 足りないバイト数
        case noSpace(Int64)

        var errorDescription: String? {
            switch self {
            case .noSpace(let lack): "空き容量が足りません。あと\(ByteCountFormatStyle(style: .file).format(lack))あけてください。"
            }
        }

        var step: NextStep? { .storage }
    }

    public let model: LocalModel
    public private(set) var state = State.missing
    /// モデルを入れ終わった時に呼ぶ。失敗した時や、やめた時も呼ぶ。
    @ObservationIgnored var onFinish: () -> Void = {}

    /// 使える形にしたモデルのフォルダ
    public let folder: URL
    /// ダウンロードした GGUF。使える形にし終わったら、なくなる。
    @ObservationIgnored private let source: URL
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ model: LocalModel, data: URL) throws {
        self.model = model
        var root = data.appending(path: "Models", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // 取り直せるファイルなので、バックアップの容量を使わない
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        source = root.appending(path: model.file)
        folder = source.deletingPathExtension()
        if model.isReady(in: folder) { state = .ready }
    }

    /// 計算する時に読むファイル
    var weights: URL { model.weights(in: folder) }

    /// 入れるのに足りない空き容量。足りていれば 0 以下。
    public var lack: Int64 { model.space(having: downloaded) - Storage.free }

    /// この iPad で、最後まで動く見込みがあるか
    public var isSuitable: Bool { DeviceStore.hasGPU && model.fits(in: ProcessInfo.processInfo.physicalMemory) }

    var isInstalling: Bool {
        switch state {
        case .downloading, .verifying, .converting: true
        case .missing, .ready, .failed: false
        }
    }

    /// 途中で止まっていたら、続きから進める
    func becameActive() {
        if state != .ready, exists(source) || exists(ResumableDownload.partial(of: source)) { install() }
    }

    public func install() {
        guard task == nil else { return }
        state = exists(source) ? .verifying : .downloading(Double(downloaded) / Double(model.bytes))
        KeepAwake.set(.model(model.name), true)
        task = Task {
            do {
                try await download()
                try await verify()
                try await prepare()
                state = .ready
            } catch is CancellationError {
                state = model.isReady(in: folder) ? .ready : .missing
            } catch {
                state = .failed(error.localizedDescription)
            }
            task = nil
            KeepAwake.set(.model(model.name), false)
            onFinish()
        }
    }

    /// やめて、途中までの分も消す
    public func cancel() {
        task?.cancel()
        for file in [source, ResumableDownload.partial(of: source)] where exists(file) { try? FileManager.default.removeItem(at: file) }
    }

    public func delete() throws {
        try FileManager.default.removeItem(at: folder)
        state = .missing
    }

    /// 保存先から folder に戻した時に呼ぶ
    func restored() {
        guard state != .ready, model.isReady(in: folder) else { return }
        // ダウンロードの途中なら、もう要らない
        cancel()
        state = .ready
        onFinish()
    }

    // MARK: 手順

    private func download() async throws {
        guard !exists(source) else { return }
        guard lack <= 0 else { throw Failure.noSpace(lack) }
        try await ResumableDownload.run(from: model.url, to: source, bytes: model.bytes) { [weak self] bytes in
            Task { @MainActor [weak self] in self?.show(downloaded: bytes) }
        }
    }

    /// 取れた分のバイト数
    private var downloaded: Int64 { ResumableDownload.size(of: ResumableDownload.partial(of: source)) }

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

    private func prepare() async throws {
        if model.isConverted { state = .converting(0) }
        let (model, source, folder) = (self.model, self.source, self.folder)
        try await run { [weak self] in
            var last = 0
            try model.prepare(source, in: folder) { ratio in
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

public enum Storage {
    /// 空き容量（バイト）
    public static var free: Int64 {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? .max
    }
}
