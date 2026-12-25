import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// 最初の画面。今日の時間割から録音を始める。
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var width: CGFloat = 0
    /// 議事録に書かれたテストの日
    @State private var exams: [ExamDates.Exam] = []

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            TimelineView(.everyMinute) { context in
                let today = Day(context.date)
                let layout = width > 900
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
                ScrollView {
                    layout {
                        VStack(spacing: 16) {
                            Notices(now: context.date, exams: exams)
                            TodayTimetable(now: context.date)
                        }
                        NearHomework(today: today)
                    }
                    .padding(24)
                }
                .navigationTitle(today.label)
            }
            .toolbar { StreakButton() }
            .background(Paper.page)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .task(id: model.library.minutes) {
                let found = await model.index.exams(in: Array(model.library.minutes.values))
                if !Task.isCancelled { exams = found }
            }
            // ボイスメモなどを横に並べて、録音をここへ運んでも取り込める
            .dropDestination(for: PickedFile.self, isEnabled: !model.recorder.isActive) { files, _ in model.readImports(files) }
        }
        .sheet(isPresented: $model.isImporting, onDismiss: model.discardImports) { ImportView() }
    }
}

private struct TodayTimetable: View {
    var now: Date
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .title2) private var numberWidth: CGFloat = 44

    var body: some View {
        let today = Day(now)
        let timetable = model.settings.timetable
        let slots = timetable.slots(on: today)
        let current = timetable.period(at: now)?.number
        let entries = model.entries.filter { $0.date == today }
        // 時間割と違う科目や、時間外に録音したもの
        let others = entries.filter { entry in !slots.contains { slot in TodayTimetable.isSame(entry, slot) } }
        VStack(spacing: 0) {
            if slots.isEmpty {
                Text(emptyText(timetable, today)).foregroundStyle(.secondary).padding(24)
                if timetable.isEmpty {
                    Button("時間割を登録する") { model.screen = .settings }.padding(.bottom, 24)
                }
            }
            ForEach(slots) { slot in
                SlotRow(slot: slot, isCurrent: slot.id == current, entries: entries.filter { TodayTimetable.isSame($0, slot) })
                Divider()
            }
            ForEach(others) { entry in
                row(entry)
                Divider()
            }
            Menu("ほかの授業を録音する", systemImage: "mic.badge.plus") {
                ForEach(model.settings.subjects, id: \.self) { subject in
                    Button(subject) { model.record(subject: subject, period: current) }
                }
            }
            .padding(16)
            .disabled(model.recorder.isActive)
            Divider()
            ImportButton()
        }
        .frame(maxWidth: .infinity)
        .background(Paper.card, in: .rect(cornerRadius: 14))
    }

    private static func isSame(_ entry: AppModel.Entry, _ slot: Timetable.Slot) -> Bool {
        entry.period == slot.id && entry.subject == slot.subject
    }

    private func emptyText(_ timetable: Timetable, _ today: Day) -> String {
        if timetable.isEmpty { return "時間割を登録すると、ここに今日の授業が出ます。" }
        guard let holiday = timetable.holiday(on: today) else { return "今日の授業はありません。" }
        return "今日は\(holiday)です。"
    }

    private func row(_ entry: AppModel.Entry) -> some View {
        let number: String = entry.period.map { String($0) } ?? "–"
        return HStack(spacing: 16) {
            Text(number).font(.title2.bold()).frame(width: numberWidth)
            VStack(alignment: .leading, spacing: 6) {
                SubjectLabel(subject: entry.subject).font(.title3.bold())
                EntryLink(entry: entry)
            }
            Spacer()
        }
        .padding(16)
    }
}

private struct SlotRow: View {
    var slot: Timetable.Slot
    var isCurrent: Bool
    var entries: [AppModel.Entry]
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .title2) private var numberWidth: CGFloat = 44

    var body: some View {
        let color: Color = isCurrent ? Color.red.opacity(0.06) : Color.clear
        HStack(spacing: 16) {
            Text(String(slot.period.number)).font(.title2.bold()).frame(width: numberWidth).accessibilityLabel("\(slot.period.number)時間目")
            VStack(alignment: .leading, spacing: 6) {
                SubjectLabel(subject: slot.subject).font(.title3.bold())
                Text(place).font(.subheadline).foregroundStyle(.secondary)
                ForEach(entries) { EntryLink(entry: $0) }
            }
            Spacer()
            recordButton.disabled(model.recorder.isActive)
        }
        .padding(16)
        .background(color)
    }

    private var place: String {
        let parts: [String] = [slot.period.label, slot.teacher, slot.room]
        return parts.filter { !$0.isEmpty }.joined(separator: "　")
    }

    @ViewBuilder private var recordButton: some View {
        let button = Button("録音", systemImage: "mic.fill") { model.record(subject: slot.subject, period: slot.period.number) }
        if isCurrent {
            button.buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

/// 画面を消して録れる「ボイスメモ」の録音や、授業の動画を取り込む
private struct ImportButton: View {
    @Environment(AppModel.self) private var model
    @State private var isPicking = false
    @State private var videos: [PhotosPickerItem] = []

    var body: some View {
        VStack(spacing: 10) {
            Button("ボイスメモの録音を取り込む", systemImage: "square.and.arrow.down") { isPicking = true }
                .buttonStyle(.borderedProminent)
            PhotosPicker(selection: $videos, maxSelectionCount: 6, matching: .videos) {
                Label("「写真」の動画から取り込む", systemImage: "video")
            }
            .buttonStyle(.bordered)
            Text("画面を消して録る時は、ボイスメモを使います。授業の後に、共有 >「ファイル」に保存 をしてから取り込みます。")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("取り込みを 1 回のタップにする方法") { model.show(.shortcut) }.buttonStyle(.bordered)
            PackageImportButton()
        }
        .padding(16)
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.audio, .movie], allowsMultipleSelection: true) { result in
            model.attempt { try model.readImports(result.get()) }
        }
        .onChange(of: videos) {
            guard !videos.isEmpty else { return }
            model.readImports(videos)
            videos = []
        }
    }
}

/// 議事録を開くボタン。まだなければ状況を出す。
private struct EntryLink: View {
    var entry: AppModel.Entry
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.open(entry.id) } label: {
            let icon = model.isShut(entry.id) ? "lock.fill" : entry.title.isEmpty ? "waveform" : "doc.text"
            Label(entry.title.isEmpty ? model.status(of: entry.id) ?? "録音" : entry.title, systemImage: icon)
                .multilineTextAlignment(.leading)
                .padding(.vertical, 6).contentShape(.rect)
        }
        .padding(.vertical, -6)
        .font(.subheadline)
    }
}

/// 初めて開いた時に受け取るファイルが、まだそろっていない
private struct PartsNotice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let problem = model.parts.problem {
            Notice(icon: "exclamationmark.triangle", title: "キーボードの辞書などを受け取れていません", message: problem) {
                Button("もう一度") { model.parts.fetch() }.buttonStyle(.bordered)
            }
        } else if model.parts.isFetching {
            Notice(icon: "arrow.down.circle", title: "キーボードの辞書などを受け取っています", message: "初めて開いた時だけです（42 MB）。終わると、漢字に変換できます。") {
                ProgressView()
            }
        }
    }
}

/// 利用者の返事や操作を待っているもの
private struct Notices: View {
    var now: Date
    var exams: [ExamDates.Exam]
    @Environment(AppModel.self) private var model
    @State private var makesWeek = false

    var body: some View {
        BackupNotice()
        if isWeekEnd, !model.hasWeekSummary() {
            Notice(icon: "calendar.badge.checkmark", title: "今週のまとめを作れます", message: "今週の議事録を、科目ごとに短くまとめます。") {
                Button("作る") { makesWeek = true }.buttonStyle(.borderedProminent)
            }
            .sheet(isPresented: $makesWeek) { DigestSheet(kind: .week) }
        }
        if let lesson = model.resumable {
            Notice(icon: "exclamationmark.arrow.circlepath", title: "\(lesson.subject)の録音が途中で止まりました", message: "そこまでの音声は残っています。") {
                Button("続きから録音する") { model.start(lesson) }.buttonStyle(.borderedProminent).tint(.red)
                Button("ここまでで終える") { model.finish(lesson) }.buttonStyle(.bordered)
            }
        }
        CollectorNotice()
        BriefingNotice(now: now)
        StudyNotice()
        PlanningNotice(now: now, exams: exams)
        if let slot = model.bell.waiting {
            Notice(icon: "bell", title: "\(Timetable.time(slot.period.start)) に、\(slot.subject)の録音を自動で始めます", message: "この画面を開いたままにしてください。触らないと暗くなります。") {
                Button("今回はしない") { model.bell.skip() }.buttonStyle(.bordered)
            }
        }
        ForEach(model.deleteRequests) { minutes in
            Notice(icon: "trash", title: "AI が「\(model.title(of: minutes))」を消そうとしています", message: "\(minutes.date.label) \(minutes.subject)") {
                Button("消してよい", role: .destructive) { Task { await model.decideDelete(minutes, approve: true) } }.buttonStyle(.bordered)
                Button("残す") { Task { await model.decideDelete(minutes, approve: false) } }.buttonStyle(.borderedProminent)
            }
        }
        if let activity = model.processor.activity {
            Notice(icon: "sparkles", title: model.lessons.lessons[activity.lessonID].map { "\($0.date.label) \($0.subject)" } ?? "処理中", message: "この間はアプリを開いたままにしてください。") {
                ActivityLabel(activity: activity)
                Spacer()
                Button("途中を見る") { model.open(activity.lessonID) }.buttonStyle(.bordered)
                Button("中止") { model.processor.cancel() }.buttonStyle(.bordered)
            }
        }
        TiredNotice()
        PartsNotice()
        if let update = model.update { UpdateNotice(update: update) }
        if model.transcriber.state != .ready {
            Notice(icon: "waveform", title: "文字起こしのモデルを入れてください", message: "授業の後の文字起こしが正確になります。") {
                LocalModelStatus(store: model.transcriber)
            }
        }
        if model.settings.engine == .local, model.writer.state != .ready {
            Notice(
                icon: "arrow.down.circle", title: "議事録を作るモデルを入れてください",
                message: model.readyWriter.map { "入れるまでは、\($0.model.name) で作ります。" } ?? "一度入れれば、圏外でも議事録を作れます。"
            ) {
                LocalModelStatus(store: model.writer)
            }
        }
        if let problem = model.syncProblem {
            Notice(icon: "arrow.triangle.2.circlepath", title: "同期できていません", message: problem) {
                Button("もう一度") { model.scheduleSync(after: .zero) }.buttonStyle(.bordered)
            }
        }
    }
}

private extension Notices {
    /// 金曜から日曜で、今週の議事録がある
    var isWeekEnd: Bool {
        let today = Day(), monday = today.adding(-((today.weekday + 5) % 7))
        return [6, 7, 1].contains(today.weekday) && model.library.minutes.values.contains { $0.date >= monday && !MinutesDigest.isDigest($0.id) }
    }
}

/// 授業が始まる前に、同じ科目の前回の要点を見せる
private struct BriefingNotice: View {
    var now: Date
    @Environment(AppModel.self) private var model

    var body: some View {
        if let slot = upcoming, let previous = previous(slot.subject, before: Day(now)) {
            Notice(icon: "clock.arrow.circlepath", title: "\(slot.subject)の前回（\(previous.date.label)）の要点", message: points(previous)) {
                Button("前回の議事録を開く") { model.open(previous.id) }.buttonStyle(.bordered)
            }
        }
    }

    /// 始まる 5 分前から、始まって 10 分までの授業
    private var upcoming: Timetable.Slot? {
        let minutes = Timetable.minutes(of: now)
        return model.settings.timetable.slots(on: Day(now)).first { $0.period.start - 5 <= minutes && minutes < $0.period.start + 10 }
    }

    private func previous(_ subject: String, before today: Day) -> Minutes? {
        model.readableMinutes.filter { $0.subject == subject && $0.date < today && !MinutesDigest.isDigest($0.id) }.max { $0.date < $1.date }
    }

    private func points(_ minutes: Minutes) -> String {
        let section = MinutesText.sections(of: minutes.body).first { $0.heading == SubjectTemplate.keyPoints }
        let lines = (section?.lines ?? []).map { MinutesText.withoutTimes(NoteLine($0).plain) }.filter { !$0.isEmpty }
        return lines.prefix(5).map { "・" + $0 }.joined(separator: "\n")
    }
}

/// 明日の持ち物と、テストまでの日数
private struct PlanningNotice: View {
    var now: Date
    var exams: [ExamDates.Exam]
    @Environment(AppModel.self) private var model

    var body: some View {
        let today = Day(now), tomorrow = today.adding(1)
        // 授業が終わった後に、次の日の持ち物を出す
        let items = Timetable.minutes(of: now) >= 15 * 60
            ? Belongings.items(on: tomorrow, timetable: model.settings.timetable, minutes: Array(model.library.minutes.values)) : []
        if !items.isEmpty {
            Notice(icon: "backpack", title: "明日（\(tomorrow.label)）の持ち物", message: items.map { "・\($0.subject): \($0.text)" }.joined(separator: "\n")) {
                EmptyView()
            }
        }
        let near = ExamDates.upcoming(exams, from: today).filter { today.days(until: $0.day) <= 21 }
        if !near.isEmpty {
            Notice(icon: "calendar.badge.exclamationmark", title: "テストまで", message: near.prefix(4).map { exam -> String in
                let days = today.days(until: exam.day)
                return "・\(exam.subject): \(days == 0 ? "今日" : "あと\(days)日")（\(exam.day.label)）"
            }.joined(separator: "\n")) {
                Button("テスト対策を開く") { model.screen = .study }.buttonStyle(.bordered)
            }
        }
    }
}

/// 勉強の計画の、今日の分
private struct StudyNotice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let today = Day(), due = model.cardsForToday(today).count
        ForEach(model.study.data.plans.filter { plan in plan.steps.contains { $0.day == today && !$0.done } }) { plan in
            Notice(icon: "calendar.badge.clock", title: "今日の勉強: \(plan.subject)（テストまであと\(today.days(until: plan.exam))日）", message: titles(plan, today)) {
                Button("勉強を開く") { model.screen = .study }.buttonStyle(.bordered)
            }
        }
        if due >= 10 {
            Notice(icon: "rectangle.stack", title: "復習するカードが\(due)枚あります") {
                Button("勉強を開く") { model.screen = .study }.buttonStyle(.bordered)
            }
        }
    }

    private func titles(_ plan: StudyPlan, _ today: Day) -> String {
        let ids = plan.steps.first { $0.day == today }?.minutes ?? []
        return ids.compactMap { model.library.minutes[$0].map { "・\($0.date.label) \(model.title(of: $0))" } }.joined(separator: "\n")
    }
}

/// 「取り込み」のフォルダにあった録音について知らせる
private struct CollectorNotice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let collector: Collector = model.collector
        if !collector.added.isEmpty {
            Notice(icon: "tray.and.arrow.down", title: "録音を取り込みました", message: collector.added.map(name).joined(separator: "、")) {
                if let lesson = collector.added.last { Button("開く") { model.open(lesson.id) }.buttonStyle(.borderedProminent) }
                Button("閉じる") { collector.dismiss() }.buttonStyle(.bordered)
            }
        }
        if !collector.unsure.isEmpty {
            Notice(icon: "questionmark.folder", title: "どの授業か分からない録音があります", message: collector.unsure.map(\.name).joined(separator: "、")) {
                Button("授業を選ぶ") { model.readImports(collector.unsure) }.buttonStyle(.borderedProminent)
                Button("後で") { collector.postpone() }.buttonStyle(.bordered)
            }
        }
        if let problem = collector.problem {
            Notice(icon: "exclamationmark.triangle", title: "取り込めない録音があります", message: problem) {
                Button("閉じる") { collector.dismiss() }.buttonStyle(.bordered)
            }
        }
    }

    private func name(_ lesson: Lesson) -> String { "\(lesson.date.label) \(periodLabel(lesson.period)) \(lesson.subject)" }
}

/// この iPad では最後まで動かなかったので、軽いやり方に変えたことを知らせる
private struct TiredNotice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let tired = model.models.filter(model.isTired)
        if !tired.isEmpty {
            Notice(icon: "tortoise", title: "軽いやり方に変えました", message: message(tired)) {
                StepButton(step: .forgive).buttonStyle(.bordered)
                Button("記録を見る") { model.show(.device) }.buttonStyle(.bordered)
            }
        }
    }

    private func message(_ tired: [ModelStore]) -> String {
        let names = tired.map(\.model.name).joined(separator: "と")
        var parts = ["\(names) が、メモリ不足のため最後まで動きませんでした。"]
        if model.isTired(model.transcriber) { parts.append("文字起こしは、iPadOS のもので行います。") }
        if let writer = model.readyWriter, model.hasTiredWriter { parts.append("議事録は、\(writer.model.name) で作ります。") }
        return parts.joined()
    }
}

/// アプリの外への保存について、選んでほしい時と、できていない時に出す
private struct BackupNotice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if case .restoring(let ratio) = model.backup.state {
            Notice(icon: "arrow.counterclockwise", title: "前のデータを戻しています") { ProgressView(value: ratio) }
        } else if model.backup.place == nil {
            Notice(
                icon: "folder.badge.plus", title: "データの保存先を選んでください",
                message: "アプリを消しても残るように、「ファイル」にも自動で保存します。「このiPad内」を選んで「開く」を押してください。前に保存したものがあれば、元に戻ります。"
            ) {
                FolderButton(title: "保存先を選ぶ").buttonStyle(.borderedProminent)
            }
        } else if case .failed(let reason) = model.backup.state {
            Notice(icon: "exclamationmark.triangle", title: "「ファイル」に保存できていません", message: reason) {
                Button("もう一度") { model.backup.saveNow() }.buttonStyle(.borderedProminent)
                FolderButton(title: "保存先を選び直す").buttonStyle(.bordered)
            }
        }
    }
}

/// データの保存先にするフォルダを選ぶ
struct FolderButton: View {
    var title: String
    /// もう 1 か所の保存先を選ぶ
    var isMirror = false
    @Environment(AppModel.self) private var model
    @State private var isPicking = false

    var body: some View {
        Button(title) { isPicking = true }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { result in
                model.attempt {
                    if isMirror { return try model.mirror.choose(result.get(), other: model.backup) }
                    try model.backup.choose(result.get())
                    model.collector.collect()
                }
            }
    }
}

private struct NearHomework: View {
    var today: Day
    @Environment(AppModel.self) private var model

    var body: some View {
        let items = model.library.homework.values
            .filter { !$0.done && ($0.due.map { today.days(until: $0) <= 7 } ?? true) }
            .sorted { ($0.due?.description ?? "9999", $0.id) < ($1.due?.description ?? "9999", $1.id) }
        VStack(alignment: .leading, spacing: 12) {
            Text("近い宿題").font(.headline)
            if items.isEmpty { Text("ありません").foregroundStyle(.secondary) }
            ForEach(items) { HomeworkRow(item: $0, today: today) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Paper.card, in: .rect(cornerRadius: 14))
    }
}
