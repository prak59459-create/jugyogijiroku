import Foundation
import MinutesCore
import Observation

/// 保存先の「取り込み」のフォルダを見て、入っている録音を取り込む。
/// 時間割でどの授業か分かるものは自動で入れ、分からないものは利用者に選んでもらう。
@MainActor @Observable
public final class Collector {
    /// 自動で入れた授業
    public private(set) var added: [Lesson] = []
    /// どの授業か分からなかった録音
    public private(set) var unsure: [Inbox.Item] = []
    public private(set) var problem: String?
    public private(set) var isReading = false

    @ObservationIgnored private unowned let model: AppModel
    /// 後で選ぶことにしたか、読めなかった録音。アプリを開き直すまで聞かない。
    @ObservationIgnored private var later: Set<Inbox.Item> = []

    init(model: AppModel) { self.model = model }

    /// アプリを開いた時と、録音が終わった時に呼ぶ
    public func collect() {
        guard !isReading, !model.recorder.isActive, model.backup.place != nil else { return }
        isReading = true
        Task {
            do { try await read() } catch { Journal.write("取り込みのフォルダを読めない: \(error.localizedDescription)") }
            isReading = false
        }
    }

    private func read() async throws {
        let items = try await model.backup.inbox { try $0.list() } ?? []
        unsure.removeAll { !items.contains($0) }
        for item in items where !later.contains(item) && !unsure.contains(item) {
            // 前に取り込んだ後、片づけられなかったもの
            guard !model.lessons.lessons.values.contains(where: { $0.source == item.key }) else {
                try await clear(item)
                continue
            }
            do {
                var recording = try await open(item)
                guard model.guessLesson(for: &recording), !model.hasLesson(like: recording), !model.recorder.isActive else {
                    recording.discard()
                    if !unsure.contains(item) { unsure.append(item) }
                    continue
                }
                let lesson = try model.save(recording)
                added.append(lesson)
                Journal.write("自動で取り込んだ: \(Int(recording.seconds))秒")
                try await clear(item)
            } catch {
                later.insert(item)
                problem = "\(item.name): \(error.localizedDescription)"
            }
        }
    }

    /// 一時的な場所に写してから読む
    public func open(_ item: Inbox.Item) async throws -> ImportedRecording {
        guard let copy = try await model.backup.inbox({ try ImportedRecording.copy($0.url(item)) }) else { throw BackupPlace.Failure.lost }
        var recording = try await ImportedRecording.read(copy)
        recording.item = item
        return recording
    }

    /// 取り込んだ後に、元のファイルをゴミ箱に移す
    public func clear(_ item: Inbox.Item) async throws {
        unsure.removeAll { $0 == item }
        _ = try await model.backup.inbox { try $0.clear(item) }
    }

    /// 分からなかった録音を、後で選ぶ
    public func postpone() {
        later.formUnion(unsure)
        unsure = []
    }

    /// 知らせを消す
    public func dismiss() {
        added = []
        problem = nil
    }
}
