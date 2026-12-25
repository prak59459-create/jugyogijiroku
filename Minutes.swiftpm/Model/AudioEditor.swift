import Foundation
import MinutesCore
import Observation

/// 録音の始めと終わりを切り取ったり、同じ授業の 2 つの録音を合わせたりする。
/// 前の録音は、保存先の「ゴミ箱」に 30 日の間残る。
@MainActor @Observable
public final class AudioEditor {
    /// 直している授業と、その説明
    public private(set) var working: [String: String] = [:]

    @ObservationIgnored private unowned let model: AppModel

    init(model: AppModel) { self.model = model }

    /// range（秒）だけを残し、印と文字起こしと議事録の時刻もそろえる
    public func trim(_ id: String, to range: ClosedRange<Double>) async throws {
        guard working[id] == nil else { return }
        try await work(on: id, "録音を切り取っています") {
            guard let source = model.lessons.audioURL(id) else { throw Processor.Failure.noAudio }
            let folder = try AudioEditor.folder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let new = folder.appending(path: "audio.m4a")
            try await AudioTrimmer.trim(source, to: range, into: new)
            try replace(id, with: new, shift: TimeShift(start: range.lowerBound, end: range.upperBound))
        }
        Journal.write("録音を切り取った")
    }

    /// 取り込んだ録音を、同じ授業の録音と合わせ、文字起こしからやり直す。合わせられなければ、別の録音として残す。
    public func join(_ recording: ImportedRecording, to id: String) throws {
        guard working[id] == nil else {
            try model.save(recording)
            return
        }
        let folder = try AudioEditor.folder(), other = folder.appending(path: "other.m4a"), kept = recording
        try FileManager.default.moveItem(at: recording.audio, to: other)
        recording.discard()
        Task {
            defer { try? FileManager.default.removeItem(at: folder) }
            do {
                let new = folder.appending(path: "audio.m4a")
                try await work(on: id, "2 つの録音を合わせています") {
                    guard let own = model.lessons.audioURL(id) else { throw Processor.Failure.noAudio }
                    let result = try await Task.detached(priority: .userInitiated) {
                        let mixed = folder.appending(path: "mixed.caf")
                        let result = try RecordingMerger.merge(own, other, into: mixed)
                        try AudioEncoder.encode(mixed, to: new)
                        return result
                    }.value
                    try replace(id, with: new, shift: TimeShift(start: result.start))
                    Journal.write("2 つの録音を合わせた: 相手の録音を使った所 \(Int(result.share * 100))%")
                }
                // 議事録は、自分で直したかもしれないので、作り直すかは選んでもらう
                model.processor.request(.transcribe, for: id)
            } catch {
                var recording = kept
                recording.audio = other
                model.attempt { try model.save(recording) }
                model.trouble = Trouble("\(error.localizedDescription)\n合わせずに、別の録音として残しました。")
            }
        }
    }

    /// その間は、文字起こしや保存先への写しをしない
    private func work(on id: String, _ label: String, _ action: @MainActor () async throws -> Void) async throws {
        if model.player.lessonID == id { model.player.unload() }
        working[id] = label
        KeepAwake.set(.editing, true)
        defer {
            working[id] = nil
            KeepAwake.set(.editing, !working.isEmpty)
            model.scheduleBackup()
            model.processor.kick()
        }
        await model.processor.leave(id)
        // 録音を終えたばかりで、まだ圧縮していないことがある
        await model.processor.compress(id)
        try await action()
    }

    private func replace(_ id: String, with file: URL, shift: TimeShift) throws {
        guard let lesson = model.lessons.lessons[id] else { return }
        try model.lessons.replaceAudio(id, with: file)
        var new = shift.applied(to: lesson)
        // 合わせた時は、相手の録音の分だけ長くなる
        if let seconds = AudioEditor.seconds(model.lessons.audioURL(id)) {
            new.duration = seconds
            if new.endedAt != nil { new.endedAt = new.startedAt.addingTimeInterval(seconds) }
        }
        try model.lessons.save(new)
        if let transcript = model.lessons.transcript(id) { try model.lessons.save(shift.applied(to: transcript), for: id) }
        try model.library.rewrite(id) { shift.applied(to: $0) }
        // 途中まで進んだ分は、時刻が合わなくなる
        model.lessons.discard(model.lessons.hearingURL(id))
        model.lessons.discard(model.lessons.writingURL(id))
    }

    private static func seconds(_ url: URL?) -> Double? { url.flatMap { try? AudioReader(url: $0, format: RecordingFile.format).duration } }

    private static func folder() throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "editing-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
