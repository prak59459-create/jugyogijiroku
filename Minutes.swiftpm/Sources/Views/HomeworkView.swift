import SwiftUI

struct HomeworkView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Homework?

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
            }
            .sheet(item: $editing) { HomeworkEditor(item: $0) }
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
                HStack(spacing: 12) {
                    SubjectLabel(subject: item.subject)
                    if let due = item.due {
                        Text("\(due.label)まで").foregroundStyle(!item.done && today.days(until: due) <= 1 ? Color.red : .secondary)
                    }
                    if item.conflictOf != nil { Text("別の版").foregroundStyle(.secondary) }
                }
                .font(.subheadline)
            }
        }
    }
}

struct HomeworkCheck: View {
    var item: Homework
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            var item = item
            item.done.toggle()
            model.attempt { try model.library.save(item) }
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
                    .disabled(item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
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
