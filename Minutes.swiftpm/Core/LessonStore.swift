import Foundation
import Observation

/// 録音と文字起こしの保管場所。授業ごとに1つのフォルダを使う。
@MainActor @Observable
public final class LessonStore {
    public private(set) var lessons: [String: Lesson] = [:]

    /// 変更があった時に呼ぶ
    @ObservationIgnored public var onChange: () -> Void = {}

    @ObservationIgnored private var folders: [String: URL] = [:]
    @ObservationIgnored private let root: URL

    public init(documents: URL) throws {
        root = documents.appending(path: "Recordings", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try load()
    }

    /// まだ読んでいないフォルダを読む。保存先からファイルを戻した後にも呼ぶ。
    public func load() throws {
        let known = Set(folders.values.map { $0.lastPathComponent })
        for folder in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) {
            guard !known.contains(folder.lastPathComponent), (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
            let lesson = (try? JSONFile.read(Lesson.self, at: folder.appending(path: Name.lesson))) ?? LessonStore.recover(folder)
            guard let lesson else { continue }
            lessons[lesson.id] = lesson
            folders[lesson.id] = folder
        }
    }

    /// 控えから戻したフォルダを読み直す
    public func reload(_ names: Set<String>) throws {
        for (id, folder) in folders where names.contains(folder.lastPathComponent) { folders[id] = nil }
        try load()
        onChange()
    }

    /// その授業のファイルを入れてあるフォルダの名前
    public func folderName(_ id: String) -> String? { folders[id]?.lastPathComponent }

    private enum Name {
        static let lesson = "lesson.json"
        static let transcript = "transcript.json"
        static let thinking = "thinking.txt"
        static let hearing = "hearing.json"
        static let writing = "writing.json"
        static let alternative = "alternative.json"
        static let voices = "voices.json"
        static let recording = "audio.caf"
        static let encoded = "audio.m4a"
    }

    /// 授業の情報が読めなくても、音声があれば一覧に出す
    private static func recover(_ folder: URL) -> Lesson? {
        let audio = [Name.recording, Name.encoded].map { folder.appending(path: $0) }.first { FileManager.default.fileExists(atPath: $0.path) }
        guard let audio else { return nil }
        let created = (try? audio.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
        return Lesson(date: Day(created), subject: "不明", startedAt: created)
    }

    // MARK: 授業

    public func save(_ lesson: Lesson) throws {
        let folder: URL
        if let known = folders[lesson.id] {
            folder = known
        } else {
            // ファイルアプリで見て分かる名前にする。後で科目を変えても、フォルダの名前はそのままにする。
            let name = MarkdownFile.name(for: Minutes(id: lesson.id, date: lesson.date, period: lesson.period, subject: lesson.subject, title: "", body: ""))
            folder = root.appending(path: String(name.dropLast(3)), directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            folders[lesson.id] = folder
        }
        try JSONFile.write(lesson, to: folder.appending(path: Name.lesson))
        lessons[lesson.id] = lesson
        onChange()
    }

    public func update(_ id: String, _ change: (inout Lesson) -> Void) throws {
        guard var lesson = lessons[id] else { return }
        change(&lesson)
        if lesson != lessons[id] { try save(lesson) }
    }

    public func delete(_ id: String) throws {
        if let folder = folders[id] { try FileManager.default.removeItem(at: folder) }
        folders[id] = nil
        lessons[id] = nil
        onChange()
    }

    // MARK: 音声

    /// 録音中に書き足すファイル
    public func recordingURL(_ id: String) -> URL? { folders[id]?.appending(path: Name.recording) }
    public func encodedURL(_ id: String) -> URL? { folders[id]?.appending(path: Name.encoded) }

    /// 再生と文字起こしに使うファイル
    public func audioURL(_ id: String) -> URL? {
        [encodedURL(id), recordingURL(id)].compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    public func audioSize(_ id: String) -> Int {
        audioURL(id).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? 0
    }

    public func deleteAudio(_ id: String) throws {
        for url in [encodedURL(id), recordingURL(id)].compactMap({ $0 }) where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        onChange()
    }

    /// 切り取ったり合わせたりしてできた m4a に置き換える
    public func replaceAudio(_ id: String, with file: URL) throws {
        guard let encoded = encodedURL(id) else { return }
        if exists(encoded) { try FileManager.default.removeItem(at: encoded) }
        try FileManager.default.moveItem(at: file, to: encoded)
        discard(recordingURL(id))
        onChange()
    }

    // MARK: 文字起こし

    public func transcriptURL(_ id: String) -> URL? { folders[id]?.appending(path: Name.transcript) }

    public func transcript(_ id: String) -> Transcript? {
        transcriptURL(id).flatMap { try? JSONFile.read(Transcript.self, at: $0) }
    }

    public func save(_ transcript: Transcript, for id: String) throws {
        guard let url = transcriptURL(id) else { return }
        try JSONFile.write(transcript, to: url)
        onChange()
    }

    // MARK: 話した人の声

    private func voicesURL(_ id: String) -> URL? { folders[id]?.appending(path: Name.voices) }

    /// 授業の中で見分けた、人ごとの声。この iPad の中だけに置き、写しは作らない。
    public func voices(_ id: String) -> LessonVoices? { voicesURL(id).flatMap { try? JSONFile.read(LessonVoices.self, at: $0) } }

    public func save(_ voices: LessonVoices, for id: String) throws {
        if let url = voicesURL(id) { try JSONFile.write(voices, to: url) }
    }

    // MARK: 途中まで進んだ分

    /// 文字起こしを、途中まで聞いた所
    public func hearingURL(_ id: String) -> URL? { folders[id]?.appending(path: Name.hearing) }
    /// 議事録を、途中まで書いた所
    public func writingURL(_ id: String) -> URL? { folders[id]?.appending(path: Name.writing) }

    public func exists(_ file: URL?) -> Bool { file.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    /// 最後までできたか、最初からやり直す時に消す
    public func discard(_ file: URL?) {
        if let file, exists(file) { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: 比べるための議事録

    private func alternativeURL(_ id: String) -> URL? { folders[id]?.appending(path: Name.alternative) }

    public func alternative(_ id: String) -> MinutesText.Generated? { alternativeURL(id).flatMap { try? JSONFile.read(MinutesText.Generated.self, at: $0) } }

    public func save(alternative: MinutesText.Generated?, for id: String) throws {
        guard let url = alternativeURL(id) else { return }
        if let alternative { try JSONFile.write(alternative, to: url) } else { discard(url) }
        onChange()
    }

    // MARK: AI が考えたこと

    private func thinkingURL(_ id: String) -> URL? { folders[id]?.appending(path: Name.thinking) }

    /// 議事録を書く前に AI が考えたこと。考えずに書いた時は nil。
    public func thinking(_ id: String) -> String? { thinkingURL(id).flatMap { try? String(contentsOf: $0, encoding: .utf8) } }

    public func save(thinking: String, for id: String) throws {
        guard let url = thinkingURL(id) else { return }
        if !thinking.isEmpty {
            try Data(thinking.utf8).write(to: url, options: .atomic)
        } else if FileManager.default.fileExists(atPath: url.path) {
            // 前に書いた時の分
            try FileManager.default.removeItem(at: url)
        }
        onChange()
    }
}
