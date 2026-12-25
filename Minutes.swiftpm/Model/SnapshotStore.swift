import Foundation
import MinutesCore
import Observation

/// 1 日 1 回の控えと、そこから元に戻すこと
@MainActor @Observable
public final class SnapshotStore {
    public private(set) var names: [String] = []
    public private(set) var isWorking = false

    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private let snapshots: Snapshots
    @ObservationIgnored private var daily: Task<Void, Never>?

    init(model: AppModel, source: BackupSource) {
        self.model = model
        snapshots = Snapshots(source: source)
        names = snapshots.names()
    }

    /// その日に初めて開いた時に控える。起動や録音のじゃまをしないように、少し待つ。
    func becameActive() {
        guard daily == nil, !names.contains(Day().description) else { return }
        daily = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            await self?.takeDaily()
            self?.daily = nil
        }
    }

    private func takeDaily() async {
        guard !isWorking, !model.recorder.isActive else { return }
        let snapshots = snapshots, name = Day().description
        do {
            names = try await Task.detached(priority: .utility) { () -> [String] in
                try snapshots.take(name)
                snapshots.clean()
                return snapshots.names()
            }.value
        } catch {
            Journal.write("控えを取れなかった: \(error.localizedDescription)")
        }
    }

    public func difference(in name: String) async -> Snapshots.Difference {
        let snapshots = snapshots, minutes = model.library.minutes, homework = model.library.homework, study = model.study.data
        let folders = Set(model.lessons.lessons.keys.compactMap { model.lessons.folderName($0) })
        return await Task.detached(priority: .userInitiated) {
            snapshots.difference(in: name, minutes: minutes, homework: homework, study: study, folders: folders)
        }.value
    }

    /// 1 つの議事録だけを戻す
    public func restore(_ minutes: Minutes) { model.attempt { try model.library.save(minutes) } }

    /// その日の状態に戻す。その日より後に作ったものは残す。戻す前の状態も控えておく。
    public func restoreAll(_ name: String) async throws {
        guard !isWorking, !model.recorder.isActive else { return }
        isWorking = true
        defer { isWorking = false }
        let snapshots = snapshots, found = await difference(in: name)
        names = try await Task.detached(priority: .userInitiated) { () -> [String] in
            try snapshots.take(Snapshots.name())
            for lesson in found.lessons + found.transcripts { try snapshots.bringBack(lesson: lesson, in: name) }
            try snapshots.bringBackAttachments(in: name)
            return snapshots.names()
        }.value
        try model.lessons.reload(Set(found.lessons + found.transcripts))
        model.attachments.load()
        for item in found.minutes { try model.library.save(item.minutes) }
        if let names = snapshots.read(NameBook.self, "names.json", in: name) { try model.library.updateNames { $0 = names.merged(with: $0) } }
        for (id, homework) in snapshots.read([String: Homework].self, "homework.json", in: name) ?? [:] {
            var homework = homework
            homework.id = id
            try model.library.save(homework)
        }
        if let old = snapshots.read(StudyData.self, "study.json", in: name) {
            try model.study.change { data in
                data.cards.merge(old.cards) { _, old in old }
                data.merge(old)
            }
        }
        for (id, extra) in snapshots.read([String: LessonExtra].self, "extras.json", in: name) ?? [:] { try model.extras.change(id) { $0 = extra } }
        if var old = snapshots.read(AppSettings.self, "settings.json", in: name) {
            // サーバーとのつながりは、今のまま使う
            old.serverURL = model.settings.serverURL
            old.deviceID = model.settings.deviceID
            model.settings = old
        }
        Journal.write("控え（\(name)）の状態に戻した")
    }
}
