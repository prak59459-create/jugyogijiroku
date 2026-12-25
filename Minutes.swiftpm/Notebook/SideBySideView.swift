import MinutesCore
import MinutesEngine
import MinutesModel
import SwiftUI

/// 2 つの授業を並べて、見比べながら復習する
struct SideBySideView: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var other: String?
    @State private var isChoosing = false

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                LessonPane(id: id)
                Divider()
                if let other {
                    LessonPane(id: other).id(other)
                } else {
                    ContentUnavailableView {
                        Label("並べる授業を選んでください", systemImage: "rectangle.split.2x1")
                    } actions: {
                        Button("授業を選ぶ") { isChoosing = true }.buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Paper.page)
            .navigationTitle("並べて見る")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button("右の授業を選ぶ", systemImage: "rectangle.righthalf.inset.filled") { isChoosing = true } }
                ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } }
            }
            .sheet(isPresented: $isChoosing) { LessonChooser(subject: subject, except: id) { other = $0 } }
        }
        .onAppear { if other == nil { other = previous } }
    }

    private var subject: String { model.library.minutes[id]?.subject ?? model.lessons.lessons[id]?.subject ?? "" }

    /// はじめは、同じ科目の前の授業を並べる
    private var previous: String? {
        guard let mine = model.library.minutes[id] else { return nil }
        let earlier = model.readableMinutes.filter { $0.subject == mine.subject && $0.id != id && $0.date <= mine.date && !MinutesDigest.isDigest($0.id) }
        return earlier.max { ($0.date, $0.period ?? 0) < ($1.date, $1.period ?? 0) }?.id
    }
}

/// 1 つの授業の、議事録か文字起こし
private struct LessonPane: View {
    let id: String
    @Environment(AppModel.self) private var model
    @State private var showsTranscript = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("表示", selection: $showsTranscript) {
                Text("議事録").tag(false)
                Text("文字起こし").tag(true)
            }
            .pickerStyle(.segmented).frame(maxWidth: 260).padding(10)
            if showsTranscript {
                TranscriptView(id: id)
            } else if let minutes = model.library.minutes[id] {
                NotebookView(minutes: minutes)
            } else {
                ContentUnavailableView("議事録はまだありません", systemImage: "waveform")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 並べる授業を選ぶ
private struct LessonChooser: View {
    var except: String
    var choose: (String) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var subject: String

    init(subject: String, except: String, choose: @escaping (String) -> Void) {
        self.except = except
        self.choose = choose
        _subject = State(initialValue: subject)
    }

    var body: some View {
        let entries = model.entries.filter { $0.id != except && (subject.isEmpty || $0.subject == subject) && !model.isShut($0.id) }
        NavigationStack {
            List(entries) { entry in
                Button {
                    choose(entry.id)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        WrapLayout(spacing: 10, lineSpacing: 2) {
                            SubjectLabel(subject: entry.subject)
                            Text("\(entry.date.label) \(periodLabel(entry.period))").foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        Text(entry.title.isEmpty ? "（題名なし）" : entry.title).font(.headline)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .overlay { if entries.isEmpty { ContentUnavailableView("ほかの授業がありません", systemImage: "book") } }
            .navigationTitle("右の授業を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    ToolbarPicker(title: "科目", current: subject.isEmpty ? "全科目" : subject, selection: $subject) {
                        Text("全科目").tag("")
                        ForEach(model.settings.subjects, id: \.self) { Text($0).tag($0) }
                    }
                }
            }
        }
    }
}
