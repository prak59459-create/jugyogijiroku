import Foundation
import Testing
@testable import MinutesCore

/// この iPad での速さとメモリの記録
@Suite struct DeviceRecordTests {
    private func run(
        _ kind: DeviceRecord.Kind = .hearing, engine: String = LocalModel.transcriber.name, lesson: String = "a", length: Double = 3000,
        stages: [DeviceRecord.Stage: Double] = [:]
    ) -> DeviceRecord.Run {
        DeviceRecord.Run(lessonID: lesson, kind: kind, engine: engine, length: length, stages: stages)
    }

    private func record(_ run: DeviceRecord.Run, _ end: DeviceRecord.Run.End, in record: inout DeviceRecord) {
        record.current = run
        record.finish(end)
    }

    @Test func estimatesFromThePace() {
        let record = DeviceRecord()
        #expect(record.left(for: run(engine: "iPadOS"), at: .hearing, ratio: 0.25, spent: 50) == 150)
        // 文字起こしのモデルでは、同じくらいの時間をかけて、もう 1 度聞く
        #expect(record.left(for: run(), at: .hearing, ratio: 0.25, spent: 50) == 350)
        var once = run()
        once.isOnce = true
        #expect(record.left(for: once, at: .hearing, ratio: 0.25, spent: 50) == 150)
        #expect(record.left(for: run(stages: [.hearing: 200]), at: .telling, ratio: 0.5, spent: 10) == 210)
        // 始めたばかりの時と、まだ一度も書いたことがない時は分からない
        #expect(record.left(for: run(), at: .hearing, ratio: 0.01, spent: 2) == nil)
        #expect(record.left(for: run(.writing), at: .reading, ratio: 0.5, spent: 30) == nil)
    }

    @Test func estimatesFromTheLastTime() throws {
        var record = DeviceRecord()
        self.record(run(stages: [.loading: 10, .hearing: 300]), .done, in: &record)
        // 半分の長さの録音なら、聞く時間も半分
        #expect(record.left(for: run(length: 1500), at: .loading, ratio: nil, spent: 4) == 160)
        // 途中で止まった分と、別のモデルの分は使わない
        self.record(run(stages: [.hearing: 5]), .stopped, in: &record)
        #expect(record.left(for: run(), at: .loading, ratio: nil, spent: 0) == 310)
        #expect(record.left(for: run(engine: "iPadOS"), at: .loading, ratio: nil, spent: 0) == nil)

        let bonsai = LocalModel.bonsai.name
        self.record(run(.writing, engine: bonsai, length: 10_000, stages: [.loading: 5, .reading: 60, .writing: 300]), .done, in: &record)
        #expect(record.left(for: run(.writing, engine: bonsai, length: 10_000), at: .reading, ratio: 0.5, spent: 30) == 330)
        #expect(record.left(for: run(.writing, engine: bonsai, length: 10_000), at: .writing, ratio: 0.75, spent: 300) == 100)

        // 話している人を見分ける時間も足す
        self.record(run(stages: [.loading: 10, .hearing: 300, .telling: 40]), .done, in: &record)
        #expect(record.left(for: run(length: 1500), at: .hearing, ratio: 0.5, spent: 60) == 80)
        #expect(record.left(for: run(length: 1500), at: .telling, ratio: 0.5, spent: 10) == 10)
        self.record(run(stages: [.loading: 10, .hearing: 300, .telling: 40, .again: 200]), .done, in: &record)
        #expect(record.left(for: run(length: 1500), at: .telling, ratio: 0.5, spent: 10) == 110)
        // もう 1 度聞くかどうかが違う時の記録は使わない
        var once = run()
        once.isOnce = true
        #expect(record.last(like: once) == nil)
    }

    @Test(arguments: [(20, "あと1分くらい"), (61, "あと約2分"), (3540, "あと約59分"), (3700, "あと約1時間2分")])
    func writesTimeLeft(seconds: Double, label: String) {
        #expect(DeviceRecord.label(left: seconds) == label)
    }

    /// 一度に聞く数を減らしていき、それでもだめなら、そのモデルを使わない
    @Test func lightens() {
        var record = DeviceRecord()
        var results: [Bool] = [], clips: [Int] = []
        for _ in 0..<4 {
            results.append(record.lighten(run(), by: 4))
            clips.append(record.clips)
        }
        #expect(results == [true, true, true, false] && clips == [4, 1, 1, 1])
        #expect(record.tired == [LocalModel.transcriber.name])
        let isLighter = record.lighten(run(.writing, engine: LocalModel.bonsai.name), by: 2)
        #expect(isLighter && record.tired.contains(LocalModel.bonsai.name))
        // iPadOS や外の AI には、軽いやり方がない
        let isOutsideLighter = record.lighten(run(engine: "iPadOS"), by: 4)
        #expect(!isOutsideLighter)
        record.forgive()
        #expect(record.clips == DeviceRecord.mostClips && record.tired.isEmpty)
    }

    /// 終わりを記録する前にアプリが落ちると、次に起動した時に分かる
    @Test func noticesCrashes() throws {
        var record = DeviceRecord()
        let nothing = record.recover()
        #expect(nothing == nil)
        record.current = run()
        record = try JSONDecoder().decode(DeviceRecord.self, from: JSONEncoder().encode(record))
        let found = record.recover(), crashed = try #require(found)
        #expect(record.current == nil && record.crashes(of: crashed) == 1)
        record.current = run()
        _ = record.recover()
        self.record(run(lesson: "b"), .done, in: &record)
        #expect(record.crashes(of: crashed) == 2)

        // 裏にいる間は、iPadOS がいつでも終わらせる
        record.current = run()
        record.current?.isAway = true
        let away = record.recover()
        #expect(away == nil && record.crashes(of: crashed) == 0)
    }

    @Test func keepsTheNewestRuns() {
        var record = DeviceRecord()
        for index in 0..<60 { self.record(run(lesson: "\(index)"), .done, in: &record) }
        #expect(record.runs.count == 50 && record.runs.first?.lessonID == "59")
    }

    /// iPad のメモリは、6GB（A16）と 4GB（A14）
    @Test func fitsInMemory() {
        #expect(LocalModel.all.allSatisfy { $0.fits(in: 5_800_000_000) })
        #expect(!LocalModel.bonsai.fits(in: 3_900_000_000) && LocalModel.lfm3.fits(in: 3_900_000_000))
        // GGUF のまま読むモデルは、もう 1 つ分の空きがなくても入る
        #expect(LocalModel.bonsai.space(having: 0) < 2_400_000_000 && LocalModel.lfm3.space(having: 0) > 2_300_000_000)
        #expect(LocalModel.bonsai.space(having: LocalModel.bonsai.bytes) < 500_000_000)
    }
}

@Suite struct TroubleTests {
    @Test func tellsWhatToDoNext() {
        #expect(Trouble(LocalWriter.Failure.memory) == Trouble("メモリが足りません。ほかのアプリを閉じてから、もう一度作ってください。", step: .again))
        #expect(LocalWriter.Failure.memory.isMemory && !LocalWriter.Failure.unfinished.isMemory)
        #expect(Trouble(LocalModel.Failure.broken).step == .models)
        #expect(Trouble(URLError(.badURL)).step == nil)
    }

    /// 新しい版で増えた「次にすること」があっても、授業の情報は読める
    @Test func readsUnknownSteps() throws {
        #expect(try JSONDecoder().decode([NextStep].self, from: Data(#"["folder","未来の操作"]"#.utf8)) == [.folder, .again])
        var lesson = Lesson(date: day("2027-04-12"), subject: "理科", startedAt: Date(timeIntervalSinceReferenceDate: 0))
        lesson.fail(Trouble("だめでした。", step: .models))
        let copy = try JSONDecoder().decode(Lesson.self, from: JSONEncoder().encode(lesson))
        #expect(copy == lesson && copy.failure == "だめでした。" && copy.step == .models)
        lesson.fail(nil)
        #expect(lesson.failure == nil && lesson.step == nil)
    }
}

@Suite struct JournalTests {
    @Test func dropsTheOldHalf() throws {
        let folder = try TemporaryFolder(), file = folder.url.appending(path: "journal.txt")
        let journal = Journal(file: file, limit: 2000)
        for index in 0..<100 { journal.write("記録 \(index)") }
        let lines = journal.text.split(separator: "\n")
        #expect(lines.last?.hasSuffix("記録 99") == true && lines.first?.hasSuffix("記録 0") == false)
        #expect(lines.allSatisfy { $0.contains("記録") } && journal.text.utf8.count <= 2000)
        withExtendedLifetime(folder) {}
    }

    @Test func writesOneLineEach() throws {
        let folder = try TemporaryFolder()
        let journal = Journal(file: folder.url.appending(path: "journal.txt"))
        journal.write("1 行目\n2 行目", at: day("2027-04-12").date)
        #expect(journal.text.hasPrefix("2027-04-12 ") && journal.text.hasSuffix(" 1 行目 2 行目\n"))
        withExtendedLifetime(folder) {}
    }
}

@Suite struct AppVersionTests {
    /// アプリは、GitHub に置いた version.json と比べて、新しい版が出たことを知る
    @Test func matchesTheFileOnGitHub() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../version.json")
        let version = try JSONDecoder().decode(AppVersion.self, from: Data(contentsOf: file))
        #expect(version.build == AppVersion.build && !version.isNew && !version.changes.isEmpty)
        #expect(AppVersion(build: AppVersion.build + 1, date: version.date, changes: []).isNew)
    }
}

/// 写しから本当に戻るかの、確かめ
@Suite struct BackupRehearsalTests {
    @Test func noticesWhatDoesNotComeBack() throws {
        let root = try TemporaryFolder()
        let source = BackupSource(documents: root.url.appending(path: "Documents"), data: root.url.appending(path: "Data"))
        let backup = BackupFolder(source: source, folder: root.url.appending(path: BackupFolder.name))
        func write(_ data: Data, _ path: String) throws {
            let file = source.url(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        for id in ["m1", "m2"] {
            let minutes = Minutes(id: id, date: day("2027-04-12"), period: 2, subject: "理科", title: id, body: "本文")
            try write(Data(MarkdownFile.text(for: minutes).utf8), "議事録/\(MarkdownFile.name(for: minutes))")
            let lesson = Lesson(id: id, date: day("2027-04-12"), period: 2, subject: "理科", startedAt: Date())
            try write(JSONEncoder().encode(lesson), "録音/\(id)/lesson.json")
            try write(Data("音声".utf8), "録音/\(id)/audio.m4a")
        }
        try write(JSONEncoder().encode(["h1": Homework(subject: "理科", text: "ワーク")]), "データ/homework.json")
        try write(Data("{}".utf8), "データ/settings.json")

        var record = BackupFolder.Record(), seen: Set<String> = []
        try backup.save(&record, seen: &seen, busy: [], checksCopies: false)
        let good = try BackupRehearsal.run(backup, deleted: [], record: record)
        #expect(good.isGood && good.minutes == 2 && good.lessons == 2 && good.homework == 1)

        // 保存先から、ファイルがなくなっていた
        try FileManager.default.removeItem(at: backup.folder.appending(path: "録音/m2"))
        try FileManager.default.removeItem(at: backup.folder.appending(path: "データ/homework.json"))
        let bad = try BackupRehearsal.run(backup, deleted: [], record: record)
        #expect(!bad.isGood && bad.missing == 2 && bad.minutes == 2 && bad.lessons == 1 && bad.homework == 0)
        // 確かめるだけなので、アプリのデータも写しも変わらない
        #expect(FileManager.default.fileExists(atPath: source.url("録音/m2/lesson.json").path))
        #expect(!FileManager.default.fileExists(atPath: backup.folder.appending(path: "録音/m2").path))
        withExtendedLifetime(root) {}
    }
}
