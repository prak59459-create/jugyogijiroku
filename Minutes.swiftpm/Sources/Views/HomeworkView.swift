import SwiftUI

struct HomeworkView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Homework?
    @State private var adding: Homework?
    @State private var showsHistory = false
    /// 議事録に書かれたテストの日
    @State private var exams: [ExamDates.Exam] = []

    var body: some View {
        let today = Day()
        NavigationStack {
            List {
                ForEach(groups(today), id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.items) { item in
                            HomeworkRow(item: item, today: today)
                                .swipeActions {
                                    Button("消す", role: .destructive) { model.attempt { try model.library.delete(.homework, id: item.id) } }
                                    Button("直す") { editing = item }
                                }
                                .contextMenu {
                                    Button("直す", systemImage: "pencil") { editing = item }
                                    if let id = item.minutesId, model.library.minutes[id] != nil {
                                        Button("議事録を開く", systemImage: "book") { model.open(id) }
                                    }
                                    if !item.done {
                                        Menu("進み具合", systemImage: "chart.bar") {
                                            ForEach([0, 25, 50, 75], id: \.self) { value in
                                                Button(value == 0 ? "まだ" : "\(value)%") { setProgress(item, value) }
                                            }
                                        }
                                    }
                                    if item.due != nil { Button("カレンダーに入れる", systemImage: "calendar.badge.plus") { adding = item } }
                                    Button("リマインダーに入れる", systemImage: "checklist") { remind([item]) }
                                }
                        }
                    }
                }
            }
            .overlay {
                if model.library.homework.isEmpty {
                    ContentUnavailableView("宿題はありません", systemImage: "checklist", description: Text("議事録に書かれた宿題がここに並びます。"))
                }
            }
            .navigationTitle("宿題")
            .toolbar {
                Button("足す", systemImage: "plus") { editing = Homework(subject: model.settings.subjects.first ?? "", text: "") }
                Menu("ほか", systemImage: "ellipsis.circle") {
                    @Bindable var model = model
                    Toggle("締切を知らせる（前の日の夜と当日の朝）", systemImage: "bell", isOn: $model.settings.notifiesDeadlines)
                    ShareLink(item: CalendarExport(events: events), preview: SharePreview("宿題とテスト")) {
                        Label("まとめてカレンダーに入れる", systemImage: "calendar")
                    }
                    Button("まだの宿題をリマインダーに入れる", systemImage: "checklist") {
                        let reminded = Set(model.study.data.reminded ?? [])
                        remind(model.library.homework.values.filter { !$0.done && !reminded.contains($0.id) })
                    }
                    Button("終えた宿題の記録", systemImage: "clock.arrow.circlepath") { showsHistory = true }
                }
            }
            .sheet(item: $editing) { HomeworkEditor(item: $0) }
            .sheet(item: $adding) { item in
                CalendarEditor(title: "\(item.subject)の宿題: \(item.text)", day: item.due ?? Day(), note: item.text) { adding = nil }
            }
            .sheet(isPresented: $showsHistory) { FinishedHomework() }
            .task(id: model.library.minutes) {
                let found = await model.index.exams(in: Array(model.library.minutes.values))
                if !Task.isCancelled { exams = found }
            }
        }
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

    private func remind(_ items: [Homework]) {
        guard !items.isEmpty else { return model.trouble = Trouble("リマインダーに入れる宿題はありません。") }
        Task {
            do {
                let count = try await ReminderMaker.add(items)
                try model.study.change { data in data.reminded = Array(Set((data.reminded ?? []) + items.map(\.id))).sorted() }
                model.trouble = Trouble("\(count)件をリマインダーに入れました。")
            } catch {
                model.report(error)
            }
        }
    }

    private func groups(_ today: Day) -> [(title: String, items: [Homework])] {
        let sorted = model.library.homework.values.sorted {
            ($0.due?.description ?? "9999", $0.id) < ($1.due?.description ?? "9999", $1.id)
        }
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

struct HomeworkRow: View {
    var item: Homework
    var today: Day
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            HomeworkCheck(item: item)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.text).strikethrough(item.done)
                WrapLayout(spacing: 12, lineSpacing: 2) {
                    SubjectLabel(subject: item.subject)
                    if let due = item.due {
                        Text("\(due.label)まで").foregroundStyle(!item.done && today.days(until: due) <= 1 ? Color.red : .secondary)
                    }
                    if item.conflictOf != nil { Text("別の版").foregroundStyle(.secondary) }
                }
                .font(.subheadline)
                if !item.done, let progress = model.study.data.progress?[item.id] {
                    ProgressView(value: Double(progress), total: 100) { Text("\(progress)% できた").font(.caption) }.frame(maxWidth: 240)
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

    var body: some View {
        Button {
            model.setDone(item, !item.done)
        } label: {
            Image(systemName: item.done ? "checkmark.circle.fill" : "circle").font(.title3)
        }
        .buttonStyle(.plain)
        .foregroundStyle(item.done ? Color.green : .secondary)
        .accessibilityLabel(item.done ? "終わった" : "まだ")
    }
}

private struct HomeworkEditor: View {
    @State var item: Homework
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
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
            List(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.text)
                    WrapLayout(spacing: 12, lineSpacing: 2) {
                        SubjectLabel(subject: item.subject)
                        if let day = finished[item.id] { Text("\(day.label)に終えた") }
                        if let due = item.due { Text("締切 \(due.label)").foregroundStyle(.secondary) }
                    }
                    .font(.subheadline)
                }
            }
            .overlay { if items.isEmpty { ContentUnavailableView("まだありません", systemImage: "checkmark.circle") } }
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

struct SubjectPicker: View {
    @Binding var subject: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let subjects = model.settings.subjects
        Picker("科目", selection: $subject) {
            // 今は使っていない科目も選んだままにできる
            ForEach(subjects.contains(subject) ? subjects : [subject] + subjects, id: \.self) { Text($0).tag($0) }
        }
    }
}
