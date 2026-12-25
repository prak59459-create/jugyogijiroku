import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

public struct HomeworkView: View {
    public init() {}

    @Environment(AppModel.self) private var model
    @State private var editing: Homework?
    @State private var adding: Homework?
    @State private var showsHistory = false
    /// 議事録に書かれたテストの日
    @State private var exams: [ExamDates.Exam] = []

    public var body: some View {
        let today = Day()
        NavigationStack {
            LookList {
                ForEach(groups(today), id: \.title) { group in
                    LookSection(group.title) {
                        ForEach(group.items) { item in row(item, today) }
                    }
                }
            }
            .overlay {
                if model.library.homework.isEmpty {
                    LookEmpty("宿題はありません", systemImage: "checklist", description: Text("議事録に書かれた宿題がここに並びます。"))
                }
            }
            .navigationTitle("宿題")
            .toolbar {
                Button { editing = Homework(subject: model.settings.subjects.first ?? "", text: "") } label: { ToolIcon("足す", icon: "plus") }
                Menu { menu } label: { ToolIcon("ほか", icon: "ellipsis.circle") }
            }
            .sheet(item: $editing) { HomeworkEditor(item: $0) }
            .sheet(item: $adding) { calendarEditor($0) }
            .sheet(isPresented: $showsHistory) { FinishedHomework() }
            .task(id: model.library.minutes) {
                let found = await model.index.exams(in: Array(model.library.minutes.values))
                if !Task.isCancelled { exams = found }
            }
        }
    }

    private func row(_ item: Homework, _ today: Day) -> some View {
        HomeworkRow(item: item, today: today)
            .swipeActions {
                Button("消す", role: .destructive) { model.attempt { try model.library.delete(.homework, id: item.id) } }
                Button("直す") { editing = item }
            }
            .contextMenu { choices(item) }
    }

    @ViewBuilder private func choices(_ item: Homework) -> some View {
        Button("直す", systemImage: "pencil") { editing = item }
        if let id = item.minutesId, model.library.minutes[id] != nil {
            Button("議事録を開く", systemImage: "book") { model.open(id) }
        }
        if !item.done { Menu("進み具合", systemImage: "chart.bar") { progressChoices(item) } }
        if item.due != nil { Button("カレンダーに入れる", systemImage: "calendar.badge.plus") { adding = item } }
        ShareLink(item: HomeworkView.line(item)) { Label("リマインダーなどに送る", systemImage: "checklist") }
    }

    @ViewBuilder private func progressChoices(_ item: Homework) -> some View {
        Button("まだ") { setProgress(item, 0) }
        Button("25%") { setProgress(item, 25) }
        Button("50%") { setProgress(item, 50) }
        Button("75%") { setProgress(item, 75) }
    }

    @ViewBuilder private var menu: some View {
        @Bindable var model = model
        Toggle("締切を知らせる（前の日の夜と当日の朝）", systemImage: "bell", isOn: $model.settings.notifiesDeadlines)
        ShareLink(item: CalendarExport(events: events), preview: SharePreview("宿題とテスト")) {
            Label("まとめてカレンダーに入れる", systemImage: "calendar")
        }
        let text = unfinished
        ShareLink(item: text) { Label("まだの宿題をリマインダーなどに送る", systemImage: "checklist") }.disabled(text.isEmpty)
        Button("終えた宿題の記録", systemImage: "clock.arrow.circlepath") { showsHistory = true }
    }

    /// ほかのアプリに送る文
    private static func line(_ item: Homework) -> String {
        let text: String = "\(item.subject): \(item.text)"
        guard let due = item.due else { return text }
        return "\(text)（\(due.label)まで）"
    }

    /// まだの宿題を、締切の近い順に 1 行ずつ
    private var unfinished: String {
        let items: [Homework] = model.library.homework.values.filter { !$0.done }
        return items.sorted(by: HomeworkView.isEarlier).map { HomeworkView.line($0) }.joined(separator: "\n")
    }

    /// 締切の近い順
    private static func isEarlier(_ a: Homework, _ b: Homework) -> Bool {
        let first: String = a.due?.description ?? "9999", second: String = b.due?.description ?? "9999"
        return first == second ? a.id < b.id : first < second
    }

    private func calendarEditor(_ item: Homework) -> some View {
        let title = "\(item.subject)の宿題: \(item.text)"
        return CalendarEditor(title: title, day: item.due ?? Day(), note: item.text) { adding = nil }
    }

    /// 宿題の締切と、議事録に書かれたテストの日
    private var events: [CalendarFile.Event] {
        let homework = model.library.homework.values.filter { !$0.done }.compactMap { item in
            item.due.map { CalendarFile.Event(id: item.id, day: $0, title: "\(item.subject)の宿題: \(item.text)") }
        }
        let tests = ExamDates.upcoming(exams, from: Day()).map { exam in
            CalendarFile.Event(id: "exam-\(exam.subject)-\(exam.day)", day: exam.day, title: "\(exam.subject)のテスト", note: exam.text)
        }
        return homework + tests
    }

    private func setProgress(_ item: Homework, _ value: Int) {
        model.attempt { try model.study.change { data in
            var progress = data.progress ?? [:]
            progress[item.id] = value == 0 ? nil : value
            data.progress = progress
        } }
    }

    private func groups(_ today: Day) -> [(title: String, items: [Homework])] {
        let sorted: [Homework] = model.library.homework.values.sorted(by: HomeworkView.isEarlier)
        func title(_ item: Homework) -> String {
            if item.done { return "終わった" }
            guard let due = item.due else { return "期限なし" }
            switch today.days(until: due) {
            case ..<0: return "期限を過ぎた"
            case 0...7: return "7日以内"
            default: return "それより後"
            }
        }
        let groups = Dictionary(grouping: sorted, by: title)
        return ["期限を過ぎた", "7日以内", "それより後", "期限なし", "終わった"].compactMap { name in groups[name].map { (name, $0) } }
    }
}

public struct HomeworkRow: View {
    public var item: Homework
    public var today: Day

    public init(item: Homework, today: Day) {
        self.item = item
        self.today = today
    }
    @Environment(AppModel.self) private var model

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            HomeworkCheck(item: item)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.text).strikethrough(item.done)
                WrapLayout(spacing: 12, lineSpacing: 2) {
                    SubjectLabel(subject: item.subject)
                    if let due = item.due {
                        Text("\(due.label)まで").foregroundStyle(!item.done && today.days(until: due) <= 1 ? Paper.record : Paper.faint)
                    }
                    if item.conflictOf != nil { Text("別の版").lookFaint() }
                }
                .font(.look(.subheadline))
                if !item.done, let progress = model.study.data.progress?[item.id] {
                    ProgressView(value: Double(progress), total: 100) { Text("\(progress)% できた").font(.look(.caption)) }.frame(maxWidth: 240)
                }
            }
            // VoiceOver では、1 件をまとめて読む
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isStaticText)
        }
    }

    private var spoken: String {
        var parts = [item.text, item.subject]
        if let due = item.due { parts.append("\(due.label)まで") }
        if item.conflictOf != nil { parts.append("別の版") }
        if !item.done, let progress = model.study.data.progress?[item.id] { parts.append("\(progress)% できた") }
        return parts.filter { !$0.isEmpty }.joined(separator: "、")
    }
}

struct HomeworkCheck: View {
    var item: Homework
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    var body: some View {
        // 文字の大きさに合わせて、印も大きくする
        let scale = min(max(textScale, 1), 1.8), side = 32 * scale, middle = 6 * textScale
        Button {
            model.setDone(item, !item.done)
        } label: {
            LookCheck(isOn: item.done, scale: scale).frame(minWidth: side, minHeight: side).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.done ? "終わった" : "まだ")
        // 1 行めの字の、まん中の高さに置く
        .alignmentGuide(.firstTextBaseline) { $0.height / 2 + middle }
    }
}

private struct HomeworkEditor: View {
    @State var item: Homework
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LookForm {
                TextField("内容", text: $item.text, axis: .vertical)
                SubjectPicker(subject: $item.subject)
                Toggle("期限がある", isOn: Binding(get: { item.due != nil }, set: { item.due = $0 ? Day() : nil }))
                if item.due != nil {
                    DatePicker("期限", selection: Binding(get: { item.due?.date ?? Date() }, set: { item.due = Day($0) }), displayedComponents: .date)
                }
            }
            .navigationTitle("宿題")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        model.attempt { try model.library.save(item) }
                        dismiss()
                    }
                    .saves()
                    .disabled(item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

/// 終えた宿題を、終えた日の新しい順に
private struct FinishedHomework: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let finished = model.study.data.finished ?? [:]
        let items = model.library.homework.values.filter(\.done).sorted { (finished[$0.id] ?? .distantPast, $0.id) > (finished[$1.id] ?? .distantPast, $1.id) }
        NavigationStack {
            LookList(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.text)
                    WrapLayout(spacing: 12, lineSpacing: 2) {
                        SubjectLabel(subject: item.subject)
                        if let day = finished[item.id] { Text("\(day.label)に終えた") }
                        if let due = item.due { Text("締切 \(due.label)").lookFaint() }
                    }
                    .font(.look(.subheadline))
                }
            }
            .overlay { if items.isEmpty { LookEmpty("まだありません", systemImage: "checkmark.circle") } }
            .navigationTitle("終えた宿題の記録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
        }
    }
}

/// 画面の上の道具の所で、1 つを選ぶメニュー。Picker をそのまま置くと、横いっぱいに広がってしまう。
struct ToolbarPicker<Value: Hashable, Choices: View>: View {
    var title: String
    /// 今、選んでいるものの名前
    var current: String
    @Binding var selection: Value
    @ViewBuilder var choices: Choices

    var body: some View {
        Menu(current) {
            Picker(title, selection: $selection) { choices }.pickerStyle(.inline)
        }
        .accessibilityLabel(title)
        .accessibilityValue(current)
    }
}

public struct SubjectPicker: View {
    @Binding public var subject: String

    public init(subject: Binding<String>) {
        _subject = subject
    }
    @Environment(AppModel.self) private var model

    public var body: some View {
        let subjects = model.settings.subjects
        Picker("科目", selection: $subject) {
            // 今は使っていない科目も選んだままにできる
            ForEach(subjects.contains(subject) ? subjects : [subject] + subjects, id: \.self) { Text($0).tag($0) }
        }
    }
}
