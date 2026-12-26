import MinutesCore
import MinutesLook
import MinutesModel
import MinutesNotebook
import SwiftUI

/// 日付を選んで、その日の状態に戻す
struct SnapshotPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let names = model.snapshots.names
        LookList {
            Section {
                ForEach(names, id: \.self) { name in
                    NavigationLink(Snapshots.label(name)) { SnapshotDetail(name: name) }
                }
                if names.isEmpty { Text("控えは、次にアプリを使った日から取り始めます。").lookFaint() }
            } footer: {
                Text("その日に初めてアプリを開いた時に、議事録、文字起こし、録音、宿題、設定をまるごと控えます。\(Snapshots.keptDays)日分を残します。変わっていない分は中身を共有するので、容量はほとんど増えません。").lookFoot()
            }
        }
        .navigationTitle("前の日に戻す")
    }
}

private struct SnapshotDetail: View {
    let name: String
    @Environment(AppModel.self) private var model
    @State private var difference: Snapshots.Difference?
    @State private var isAsking = false
    @State private var isDone = false

    var body: some View {
        LookList {
            if let difference {
                if difference.isEmpty {
                    Text(isDone ? "\(Snapshots.label(name)) の状態に戻しました。" : "この控えと今とで、変わったものや消したものはありません。").lookFaint()
                } else {
                    Section {
                        if model.snapshots.isWorking {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("戻しています")
                            }
                        } else {
                            Button("この日の状態にまるごと戻す") { isAsking = true }.disabled(model.recorder.isActive)
                        }
                    } footer: {
                        Text("この日より後に作ったものは、そのまま残ります。戻す前の状態も控えるので、後でやり直せます。").lookFoot()
                    }
                    if !others(difference).isEmpty {
                        LookSection("まるごと戻すと変わるもの") { ForEach(others(difference), id: \.self) { Text($0) } }
                    }
                    if !difference.minutes.isEmpty { LookSection("この後に変えたか、消した議事録") { ForEach(difference.minutes) { row($0) } } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(Snapshots.label(name))
        .task { await load() }
        .confirmationDialog("\(Snapshots.label(name)) の状態に戻しますか？", isPresented: $isAsking, titleVisibility: .visible) {
            Button("戻す", role: .destructive) { restoreAll() }
        }
    }

    private func row(_ item: Snapshots.Difference.Item) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                WrapLayout(spacing: 10, lineSpacing: 2) {
                    SubjectLabel(subject: item.minutes.subject)
                    Text("\(item.minutes.date.label) \(periodLabel(item.minutes.period))").lookFaint()
                    if item.isGone { Text("消した").foregroundStyle(Paper.record) }
                }
                .font(.look(.subheadline))
                Text(model.title(of: item.minutes)).font(.look(.headline))
            }
            Spacer(minLength: 0)
            Button("戻す") {
                model.snapshots.restore(item.minutes)
                Task { await load() }
            }
            .buttonStyle(.look)
        }
    }

    private func others(_ difference: Snapshots.Difference) -> [String] {
        var lines: [String] = []
        if !difference.lessons.isEmpty { lines.append("消した録音と文字起こし: \(difference.lessons.count)件") }
        if !difference.transcripts.isEmpty { lines.append("変えた文字起こし: \(difference.transcripts.count)件") }
        if difference.homework > 0 { lines.append("変えたか、消した宿題: \(difference.homework)件") }
        if difference.cards > 0 { lines.append("消した一問一答のカード: \(difference.cards)枚") }
        if difference.hasSettings { lines.append("設定（時間割、辞書、科目の項目など）") }
        return lines
    }

    private func load() async { difference = await model.snapshots.difference(in: name) }

    private func restoreAll() {
        Task {
            do {
                try await model.snapshots.restoreAll(name)
                isDone = true
            } catch {
                model.report(error)
            }
            await load()
        }
    }
}
