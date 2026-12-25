import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

/// 先生が「テストに出す」「大事」と言った所
struct EmphasisList: View {
    let id: String
    var items: [Emphasis]
    @Environment(AppModel.self) private var model

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        TimeButton(time: item.time) { model.play(id, from: item.time) }
                        Text(item.kind == .exam ? "テスト" : "大事").font(.caption.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(item.kind == .exam ? Mark.Kind.exam.color : Mark.Kind.important.color, in: .capsule)
                        Text(item.text).font(.subheadline)
                    }
                }
            }
            .padding(.top, 8)
        } label: {
            Label("先生が強調した所（\(items.count)）", systemImage: "exclamationmark.bubble")
        }
        .tint(Color.secondary)
        .padding(.vertical, 8)
    }
}

/// 見出しの所だけを書き直させる
struct RewriteSheet: View {
    let id: String
    let heading: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var request = ""
    @State private var engine: SummaryEngine?
    @State private var isWorking = false
    @State private var problem: String?
    /// 書き直す前の本文。元に戻せるように残す。
    @State private var before: String?

    private static let choices = [
        "もっとくわしく書いてください。", "例を足してください。", "短くまとめてください。", "やさしい言葉で書き直してください。",
        "表にしてください。", "年表にしてください。", "流れ図にしてください。",
    ]

    var body: some View {
        NavigationStack {
            LookForm {
                Section("どう直すか") {
                    ForEach(Self.choices, id: \.self) { choice in
                        let color: Color = request == choice ? Paper.accent : Paper.ink
                        Button(choice) { request = choice }.foregroundStyle(color)
                    }
                    TextField("自分で頼む（例: 図の説明を足して）", text: $request, axis: .vertical)
                }
                Section {
                    EnginePicker(engine: $engine)
                    if isWorking { Working(label: "書き直しています") }
                    if let problem { Text(problem).foregroundStyle(Paper.record) }
                    if before != nil {
                        Label("書き直しました。", systemImage: "checkmark.circle").foregroundStyle(Paper.named("green"))
                        Button("元に戻す", systemImage: "arrow.uturn.backward") { restore() }
                    }
                }
            }
            .navigationTitle("「\(heading)」を書き直させる")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { closeButton }
                ToolbarItem(placement: .confirmationAction) { Button("書き直させる") { run() }.disabled(!canRun) }
            }
        }
        .interactiveDismissDisabled(isWorking)
    }

    private var closeButton: some View {
        let title: String = before == nil ? "やめる" : "閉じる"
        return Button(title) { dismiss() }
    }

    private var canRun: Bool { !isWorking && !request.trimmingCharacters(in: .whitespaces).isEmpty }

    private func restore() {
        if let before { model.restore(id, body: before) }
        before = nil
    }

    private func run() {
        isWorking = true
        problem = nil
        Task {
            do {
                let old = try await model.rewrite(heading, in: id, request: request, engine: engine)
                if before == nil { before = old }
            } catch {
                problem = error.localizedDescription
            }
            isWorking = false
        }
    }
}

/// 議事録の 1 行が、授業のどの発言をもとにしているか
struct SourcesSheet: View {
    let id: String
    let line: String
    let utterances: [Utterance]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let sources = SourceFinder.sources(for: line, in: utterances, limit: 4)
        NavigationStack {
            List {
                Section("議事録の行") { Text(NoteLine(line).plain) }
                Section("元の発言") {
                    if sources.isEmpty { Text("授業の中に、同じ言葉が見つかりませんでした。").foregroundStyle(.secondary) }
                    ForEach(sources) { utterance in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Button(Clock.text(utterance.start), systemImage: "play.circle") { model.play(id, from: utterance.start) }
                                .monospacedDigit().buttonStyle(.borderless)
                            Text(utterance.text)
                        }
                    }
                }
            }
            .navigationTitle("元の発言")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
        }
    }
}

/// 同じ授業を 2 回書かせた議事録を、並べて比べる
struct CompareMinutes: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let current = model.library.minutes[id], other = model.lessons.alternative(id)
        NavigationStack {
            ScrollView {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) { columns(current, other) }
                    VStack(alignment: .leading, spacing: 24) { columns(current, other) }
                }
                .padding(20)
            }
            .onBackdrop()
            .navigationTitle("書き比べ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("新しい方にする") {
                        model.useAlternative(id)
                        dismiss()
                    }
                    .disabled(other == nil)
                }
            }
        }
    }

    @ViewBuilder private func columns(_ current: Minutes?, _ other: MinutesText.Generated?) -> some View {
        column("今の議事録", title: current?.title ?? "", body: current?.body ?? "")
        column("新しく書いた議事録", title: other?.title ?? "", body: other?.body ?? "")
    }

    private func column(_ label: String, title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(title).font(.title3.bold())
            Text(body).font(.callout).textSelection(.enabled)
        }
        .frame(minWidth: 300, maxWidth: .infinity, alignment: .topLeading)
        .padding(16)
        .background(Paper.card, in: .rect(cornerRadius: 14))
    }
}

/// どの AI に頼むかを選ぶ。nil は、設定のとおり。
struct EnginePicker: View {
    @Binding var engine: SummaryEngine?
    @Environment(AppModel.self) private var model

    var body: some View {
        let engines: [SummaryEngine] = SummaryEngine.allCases.filter { model.canSummarize(with: $0) }
        Picker("使う AI", selection: $engine) {
            Text("設定のとおり").tag(SummaryEngine?.none)
            ForEach(engines) { Text($0.label).tag(SummaryEngine?.some($0)) }
        }
    }
}

/// 待っている間の印
public struct Working: View {
    public let label: String

    public init(label: String) {
        self.label = label
    }

    public var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(label)
        }
    }
}

/// 何回分かの議事録や、1 週間の議事録をまとめる
public struct DigestSheet: View {
    public enum Kind { case unit, week }

    public var kind: Kind

    public init(kind: Kind) {
        self.kind = kind
    }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var subject = ""
    @State private var unit = ""
    @State private var chosen: Set<String> = []
    @State private var engine: SummaryEngine?
    @State private var isWorking = false
    @State private var problem: String?

    public var body: some View {
        NavigationStack {
            LookForm {
                if kind == .unit {
                    Section {
                        TextField("単元の名前（例: 光の性質）", text: $unit)
                        SubjectPicker(subject: $subject)
                    }
                    Section("まとめる授業（\(chosen.count)）") {
                        ForEach(candidates) { minutes in
                            Toggle(isOn: isChosen(minutes.id)) {
                                Text(minutes.title)
                                Text(minutes.date.label + " " + periodLabel(minutes.period))
                            }
                        }
                    }
                } else {
                    Section {
                        Text("今週の月曜から日曜までの議事録を、科目ごとに短くまとめます。")
                    }
                }
                Section {
                    EnginePicker(engine: $engine)
                    if isWorking { Working(label: "まとめています") }
                    if let problem { Text(problem).foregroundStyle(Paper.record) }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("作る") { run() }.disabled(!canRun) }
            }
            .onAppear { if subject.isEmpty { subject = model.settings.subjects.first ?? "" } }
            .onChange(of: subject) { chosen = Set(candidates.suffix(4).map(\.id)) }
        }
        .interactiveDismissDisabled(isWorking)
    }

    private var title: String { kind == .unit ? "単元のまとめを作る" : "今週のまとめを作る" }

    private var canRun: Bool {
        if isWorking { return false }
        if kind == .week { return true }
        return chosen.count >= 2 && !unit.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func isChosen(_ id: String) -> Binding<Bool> {
        Binding(get: { chosen.contains(id) }, set: { isOn in
            if isOn { chosen.insert(id) } else { chosen.remove(id) }
        })
    }

    private var candidates: [Minutes] {
        model.readableMinutes.filter { $0.subject == subject && !MinutesDigest.isDigest($0.id) }.sorted { $0.date < $1.date }
    }

    private func run() {
        isWorking = true
        problem = nil
        Task {
            do {
                let id = kind == .unit
                    ? try await model.makeUnitSummary(of: Array(chosen), unit: unit.trimmingCharacters(in: .whitespaces), engine: engine)
                    : try await model.makeWeekSummary(engine: engine)
                dismiss()
                model.open(id)
            } catch {
                problem = error.localizedDescription
            }
            isWorking = false
        }
    }
}

/// 全部の授業から、先生が「テストに出す」「大事」と言った所を集める
public struct EmphasisPage: View {
    public init() {}

    @Environment(AppModel.self) private var model
    /// 授業ごとの、強調した所
    private struct Group: Identifiable, Sendable {
        var lesson: Lesson
        var items: [Emphasis]
        var id: String { lesson.id }
    }

    @State private var found: [Group] = []
    @State private var isReading = true
    @State private var subject = ""

    public var body: some View {
        List {
            ForEach(shown) { group in
                Section {
                    ForEach(group.items, id: \.self) { item in row(item, in: group.lesson.id) }
                } header: {
                    Button(name(group.lesson)) { model.open(group.lesson.id) }
                }
            }
        }
        .overlay {
            if isReading {
                ProgressView()
            } else if found.isEmpty {
                LookEmpty("まだありません", systemImage: "exclamationmark.bubble", description: Text("先生が「テストに出す」「大事」と言った所や、録音中に「テスト」の印を付けた所が、ここに集まります。"))
            }
        }
        .navigationTitle("テストに出る所")
        .toolbar {
            ToolbarPicker(title: "科目", current: subject.isEmpty ? "全科目" : subject, selection: $subject) {
                Text("全科目").tag("")
                ForEach(model.settings.subjects, id: \.self) { Text($0).tag($0) }
            }
        }
        .task { await read() }
    }

    private var shown: [Group] { subject.isEmpty ? found : found.filter { $0.lesson.subject == subject } }

    private func name(_ lesson: Lesson) -> String {
        let title: String = model.library.minutes[lesson.id]?.title ?? ""
        return [lesson.date.label, lesson.subject, title].joined(separator: " ")
    }

    private func row(_ item: Emphasis, in id: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button(Clock.text(item.time), systemImage: "play.circle") { model.play(id, from: item.time) }
                .monospacedDigit().buttonStyle(.borderless)
            if item.kind == .exam { Text("テスト").font(.caption.bold()).foregroundStyle(Mark.Kind.exam.color) }
            Text(item.text)
        }
    }

    private func read() async {
        let lessons = model.lessons.lessons.values.filter { !model.isShut($0.id) }.sorted { $0.startedAt > $1.startedAt }
        let files = lessons.compactMap { lesson in model.lessons.transcriptURL(lesson.id).map { (lesson, $0) } }
        found = await Task.detached(priority: .userInitiated) { () -> [Group] in
            files.compactMap { file -> Group? in
                guard let transcript = try? JSONFile.read(Transcript.self, at: file.1), transcript.complete else { return nil }
                let items = EmphasisFinder.find(in: transcript, marks: file.0.marks)
                return items.isEmpty ? nil : Group(lesson: file.0, items: items)
            }
        }.value
        isReading = false
    }
}

/// 議事録の書き方の設定
public struct WritingSettings: View {
    public init() {}

    @Environment(AppModel.self) private var model

    public var body: some View {
        @Bindable var model = model
        LookForm {
            Section {
                Picker("長さ", selection: $model.settings.minutesLength) {
                    ForEach(MinutesLength.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("授業ごとにも、議事録の「その他」から変えられます。")
            }
            Section {
                TextField("例: 図や表を多めに。英語の授業では英文も書いて。", text: $model.settings.minutesRequest, axis: .vertical).lineLimit(2...6)
            } header: {
                Text("AI への頼み方")
            } footer: {
                Text("どの科目の議事録にも伝えます。科目ごとの頼み方は「科目と議事録の項目」で書けます。")
            }
            Section {
                Toggle("前回の議事録とのつながりを書く", isOn: $model.settings.linksPrevious)
            } footer: {
                Text("同じ科目の前回の要点と比べて、「前回とのつながり」を 1、2 文で書きます。")
            }
        }
        .navigationTitle("議事録の書き方")
    }
}
