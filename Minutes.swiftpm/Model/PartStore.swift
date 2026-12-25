import Foundation
import MinutesCore
import Observation

/// 初めて開いた時に受け取るファイルを置いておく。受け取れるまでは、アプリに戻るたびに続きから取る。
@MainActor @Observable
public final class PartStore {
    public private(set) var isFetching = false
    /// 受け取れなかった理由
    public private(set) var problem: String?
    /// 1 つ受け取るたびに呼ぶ
    @ObservationIgnored var onArrival: () -> Void = {}

    @ObservationIgnored private var folder: URL
    @ObservationIgnored private var task: Task<Void, Never>?

    init(data: URL) {
        folder = data.appending(path: "Parts", directoryHint: .isDirectory)
    }

    /// 受け取ってあれば、その場所
    public subscript(part: AppPart) -> URL? {
        let file: URL = folder.appending(path: part.file)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// 受け取っている途中なら、終わるまで待つ
    public func file(_ part: AppPart) async -> URL? {
        if self[part] == nil, let task { await task.value }
        return self[part]
    }

    public func fetch() {
        guard task == nil, AppPart.all.contains(where: { self[$0] == nil }) else { return }
        isFetching = true
        problem = nil
        let folder = self.folder
        task = Task {
            do {
                for part in AppPart.all where self[part] == nil {
                    try await part.fetch(into: folder)
                    onArrival()
                }
                // 取り直せるファイルなので、バックアップの容量を使わない
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try self.folder.setResourceValues(values)
            } catch {
                problem = error.localizedDescription
                Journal.write("辞書などを受け取れなかった: \(error.localizedDescription)")
            }
            isFetching = false
            task = nil
        }
    }
}
