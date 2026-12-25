import Foundation
import MinutesCore
import Observation
import UIKit

/// データを、アプリの外のフォルダにも自動で保存する。
/// アプリの中のデータは、アプリや Swift Playground のプロジェクトを消すと、一緒に消えてしまう。
@MainActor @Observable
public final class BackupStore {
    public enum State: Equatable {
        case idle
        /// 写しから戻している。戻し終わった割合。
        case restoring(Double)
        case saving
        case failed(String)
    }

    enum Failure: Guided {
        case unreadable(Int)
        /// もう 1 か所に、同じフォルダを選んだ
        case samePlace

        var errorDescription: String? {
            switch self {
            case .samePlace: "1 か所目と同じフォルダです。別の場所を選んでください。"
            case .unreadable(let count): "\(count)個のファイルを戻せませんでした。保存先が iCloud なら、電波のある所でもう一度試してください。"
            }
        }

        var step: NextStep? { .folder }
    }

    private struct Memory: Codable, Sendable {
        var place: BackupPlace?
        var record = BackupFolder.Record()
        var savedAt: Date?
        /// 利用者が消したモデルのフォルダの名前。写しも消したら nil に戻す。
        var dropped: Set<String>?
        /// 最後に、戻せるかを確かめた結果
        var rehearsal: BackupRehearsal?
    }

    public private(set) var state = State.idle
    public private(set) var isRehearsing = false
    private var memory: Memory

    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private let source: BackupSource
    @ObservationIgnored private let file: URL
    /// もう 1 か所の保存先。写すだけで、ここからは戻さない。
    @ObservationIgnored private let isMirror: Bool
    /// 2 か所の保存先を、同時には動かさない
    private static var last: Task<Void, Never>?
    /// 起動した時に、なかったか壊れていたファイル。写しから戻す。
    @ObservationIgnored private var lost: Set<String>
    @ObservationIgnored private var needsRestore = true
    @ObservationIgnored private var needsCheck = true
    @ObservationIgnored private var isDirty = false
    /// この起動の間に、アプリにあったファイル。ここから消えたものは、アプリで消したと分かる。
    @ObservationIgnored private var seen: Set<String> = []
    @ObservationIgnored private var isHeld = false
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var runsAgain = false
    @ObservationIgnored private var waiting: Task<Void, Never>?

    init(model: AppModel, source: BackupSource, lost: Set<String> = [], isMirror: Bool = false) {
        self.model = model
        self.source = source
        self.lost = lost
        self.isMirror = isMirror
        needsRestore = !isMirror
        file = source.data.appending(path: isMirror ? "backup-2.json" : "backup.json")
        memory = JSONFile.readOrSetAside(Memory.self, at: file).value ?? Memory()
    }

    /// 保存先の名前。まだ選んでいなければ nil。
    public var place: String? { memory.place?.label }
    public var savedAt: Date? { memory.savedAt }
    public var rehearsal: BackupRehearsal? { memory.rehearsal }

    // MARK: 利用者の操作

    /// 選んだフォルダに保存する。前に保存したフォルダなら、アプリにないものをそこから戻す。
    /// もう 1 か所の時は、1 か所目を other に渡す。
    public func choose(_ folder: URL, other: BackupStore? = nil) throws {
        let place = try BackupPlace(picked: folder)
        if let other, other.memory.place?.label == place.label { throw Failure.samePlace }
        memory.place = place
        memory.record.copies = [:]
        memory.savedAt = nil
        if !isMirror {
            lost = Set(BackupSource.merged)
            needsRestore = true
        }
        // 写し終わる前にアプリが終わっても、選んだ場所は残す
        try? JSONFile.write(memory, to: file)
        saveNow()
    }

    /// ここへの保存をやめる。写した分は、そのまま残る。
    public func forget() throws {
        waiting?.cancel()
        memory = Memory()
        try JSONFile.write(memory, to: file)
        state = .idle
    }

    public func saveNow() {
        needsCheck = true
        waiting?.cancel()
        Task { await run() }
    }

    /// 入れ直した時に本当に戻るかを、別の場所に戻して確かめる
    public func rehearse() async throws {
        guard let place = memory.place, !isRehearsing else { return }
        isRehearsing = true
        defer { isRehearsing = false }
        // 変えたばかりの分も写してから比べる
        await run()
        let source = source, record = memory.record
        let deleted = Set(model.library.sync.minutes.filter { $0.value.deleted }.keys)
        let result = try await aside {
            var place = place
            return try place.use { try BackupRehearsal.run(BackupFolder(source: source, folder: $0), deleted: deleted, record: record) }
        }
        guard memory.place == place else { return }
        memory.rehearsal = result
        Journal.write("写しから戻せるかの確認: \(result.label)")
        try await write()
    }

    /// しばらく確かめていなければ、使っていない間に確かめる
    private func rehearseIfNeeded() async {
        guard memory.savedAt != nil, state == .idle, !isHeld else { return }
        let last = memory.rehearsal?.date ?? .distantPast
        guard Date().timeIntervalSince(last) > TimeInterval(BackupRehearsal.interval * 24 * 60 * 60) else { return }
        try? await rehearse()
    }

    /// 利用者がモデルを消した時に呼ぶ。次に起動した時に戻さないよう、写しも消す。
    func dropModel(_ folder: URL) {
        memory.dropped = (memory.dropped ?? []).union([folder.lastPathComponent])
        schedule()
    }

    /// 保存先の「取り込み」のフォルダを使う。保存先を選んでいなければ nil。
    func inbox<T: Sendable>(_ work: @escaping @Sendable (Inbox) throws -> T) async throws -> T? {
        guard let place = memory.place else { return nil }
        return try await aside {
            var place = place
            return try place.use { try work(Inbox(folder: $0)) }
        }
    }

    // MARK: 保存する時

    /// 変更があった時に呼ぶ。続けて変わった分をまとめるため、少し待ってから写す。
    func schedule() {
        isDirty = true
        guard memory.place != nil, !isHeld else { return }
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { await run() }
        }
    }

    /// 録音の間は電池を節約し、終わってからまとめて写す
    func hold() { isHeld = true }

    func release() {
        isHeld = false
        if isDirty { schedule() }
    }

    /// 起動した時は、アプリからなくなったファイルがないかを確かめる。前に失敗した分もやり直す。
    func becameActive() {
        guard memory.place != nil else { return }
        if needsRestore || isDirty || seen.isEmpty { saveNow() }
        guard !isMirror else { return }
        Task {
            try? await Task.sleep(for: .seconds(60))
            await rehearseIfNeeded()
        }
    }

    /// 待っている分を、アプリが止まる前に写す
    func enteredBackground() {
        guard isDirty, memory.place != nil else { return }
        waiting?.cancel()
        let time = BackgroundTime()
        Task {
            await run()
            time.end()
        }
    }

    private func run() async {
        guard !isRunning else {
            runsAgain = true
            return
        }
        isRunning = true
        let time = BackgroundTime(), previous = BackupStore.last
        let work = Task {
            await previous?.value
            await self.work()
        }
        BackupStore.last = work
        await work.value
        time.end()
        isRunning = false
        // 終わる間際に頼まれた分
        if runsAgain { await run() }
    }

    private func work() async {
        repeat {
            runsAgain = false
            do {
                try await copy()
                state = .idle
            } catch {
                isDirty = true
                needsCheck = true
                state = .failed(error.localizedDescription)
            }
        } while runsAgain
    }

    private func copy() async throws {
        guard let place = memory.place else { return }
        isDirty = false
        let source = source
        let here = try await aside { Set(source.list().keys) }
        let gone = seen.subtracting(here)
        seen = here
        if !gone.isEmpty {
            // 保存先を開けない時も、消したことは覚えておく。次に起動した時に、写しから戻さないため。
            memory.record.deleted.formUnion(gone)
            try await write()
        }
        if needsRestore { try await restore(from: place) }
        // 途中で保存先を選び直した時は、そちらでやり直す
        guard memory.place == place else { return }

        state = .saving
        let old = memory, seenBefore = seen, busy = model.busyFolders, checks = needsCheck
        needsCheck = false
        let models = isMirror ? [] : model.models.map { (folder: $0.folder, isReady: $0.state == .ready) }
        let result = try await aside {
            var opened = place, record = old.record, seen = seenBefore, failure: Error?, restored: Set<URL> = []
            try opened.use { folder in
                let backup = BackupFolder(source: source, folder: folder)
                do { try backup.save(&record, seen: &seen, busy: busy, checksCopies: checks) } catch { failure = error }
                for model in models {
                    if model.isReady {
                        backup.saveModel(model.folder)
                    } else if old.dropped?.contains(model.folder.lastPathComponent) == true {
                        backup.dropModel(model.folder)
                    } else if backup.restoreModel(to: model.folder) {
                        restored.insert(model.folder)
                    }
                }
            }
            return (place: opened, record: record, seen: seen, failure: failure, restored: restored)
        }
        seen = result.seen
        for store in model.models where result.restored.contains(store.folder) { store.restored() }
        guard memory.place == place else { return }
        memory.place = result.place
        memory.record = result.record
        if memory.dropped == old.dropped { memory.dropped = nil }
        if result.failure == nil { memory.savedAt = Date() }
        try await write()
        if let failure = result.failure { throw failure }
    }

    private func restore(from place: BackupPlace) async throws {
        state = .restoring(0)
        let source = source, names = lost, record = memory.record
        let deleted = Set(model.library.sync.minutes.filter { $0.value.deleted }.keys)
        let report: @Sendable (Double) -> Void = { [weak self] ratio in
            Task { @MainActor [weak self] in self?.show(ratio) }
        }
        let restored = try await aside {
            var place = place
            return try place.use { folder in
                BackupFolder(source: source, folder: folder).restore(merging: names, deleted: deleted, record: record, progress: report)
            }
        }
        if restored.count > 0 || !restored.merged.isEmpty { try model.absorb(restored.merged) }
        memory.record.deleted.formUnion(restored.outdated)
        // 戻せなかったものがある間は、写しに手を付けない
        guard restored.failures == 0 else { throw Failure.unreadable(restored.failures) }
        // 戻している間に保存先を選び直した時は、そちらからも戻す
        guard memory.place == place else { return }
        lost = []
        needsRestore = false
    }

    private func show(_ ratio: Double) {
        if case .restoring = state { state = .restoring(ratio) }
    }

    private func write() async throws {
        let memory = memory, file = file
        try await aside { try JSONFile.write(memory, to: file) }
    }

    /// 時間のかかる処理を、画面を止めずに行う
    private func aside<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await DispatchQueue.global(qos: .utility).run(work)
    }
}

/// アプリが裏に回っても、始めたことを少しの間続けられるようにする
@MainActor
final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask { [weak self] in
            // 終わらせないと、アプリごと止められる
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
