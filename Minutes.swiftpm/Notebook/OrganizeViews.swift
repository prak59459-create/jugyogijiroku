import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

/// 授業の単元とタグを決める
struct ExtraEditor: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var unit = ""
    @State private var tags = ""

    var body: some View {
        NavigationStack {
            LookForm {
                Section {
                    TextField("単元（例: 光の性質）", text: $unit)
                    if !model.extras.units.isEmpty {
                        ScrollView(.horizontal) {
                            HStack { ForEach(model.extras.units, id: \.self) { name in Button(name) { unit = name }.buttonStyle(.look) } }
                        }
                    }
                } header: {
                    LookCaption("単元")
                }
                Section {
                    TextField("タグ（、で区切る）", text: $tags)
                } header: {
                    LookCaption("タグ")
                } footer: {
                    Text("一覧で、単元やタグごとに絞り込めます。").lookFoot()
                }
            }
            .navigationTitle("単元とタグ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let names = tags.components(separatedBy: CharacterSet(charactersIn: "、,， ")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        model.attempt {
                            try model.extras.change(id) { extra in
                                extra.unit = unit.trimmingCharacters(in: .whitespaces).isEmpty ? nil : unit.trimmingCharacters(in: .whitespaces)
                                extra.tags = Array(Set(names)).sorted()
                            }
                        }
                        dismiss()
                    }
                    .saves()
                }
            }
            .onAppear {
                unit = model.extras[id].unit ?? ""
                tags = model.extras[id].tags.joined(separator: "、")
            }
        }
    }
}

/// 月ごとのカレンダーで、授業のある日を選ぶ
public struct CalendarPage: View {
    public init() {}

    @Environment(AppModel.self) private var model
    @State private var month = Day()
    @State private var chosen: Day?

    public var body: some View {
        let first = Day(String(format: "%04d-%02d-01", month.year, month.month)) ?? month
        let offset = first.weekday - 1, count = Day.calendar.range(of: .day, in: .month, for: first.date)?.count ?? 30
        let weeks = (offset + count + 6) / 7
        let byDay = Dictionary(grouping: model.entries, by: \.date)
        LookList {
            Section {
                HStack {
                    IconButton("前の月", icon: "chevron.left") { month = first.adding(-1) }.labelStyle(.iconOnly)
                    Spacer()
                    Text("\(String(month.year))年\(month.month)月").font(.look(.headline))
                    Spacer()
                    IconButton("次の月", icon: "chevron.right") { month = first.adding(count) }.labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    GridRow { ForEach(Day.weekdayNames, id: \.self) { Text($0).font(.look(.caption)).frame(maxWidth: .infinity) } }
                    ForEach(0..<weeks, id: \.self) { week in
                        let start: Int = week * 7 - offset
                        GridRow {
                            ForEach(0..<7, id: \.self) { column in
                                if start + column >= 0, start + column < count {
                                    let day = first.adding(start + column)
                                    dayButton(day, byDay[day] ?? [])
                                } else {
                                    Color.clear.frame(height: 44)
                                }
                            }
                        }
                    }
                }
            }
            if let chosen {
                LookSection(chosen.label) { list(byDay[chosen] ?? []) }
            }
        }
        .navigationTitle("カレンダー")
    }

    private func dayButton(_ day: Day, _ entries: [AppModel.Entry]) -> some View {
        let back: Color = chosen == day ? Paper.accent.opacity(0.2) : Color.clear
        return Button { chosen = day } label: {
            VStack(spacing: 2) {
                Text(String(day.day)).font(.look(.callout))
                HStack(spacing: 2) {
                    ForEach(entries.prefix(4)) { entry in
                        Circle().fill(SubjectLabel.color(of: entry.subject, in: model.settings.templates)).frame(width: 6, height: 6)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(back, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.label)、授業 \(entries.count)")
    }

    @ViewBuilder private func list(_ entries: [AppModel.Entry]) -> some View {
        if entries.isEmpty { Text("この日の議事録はありません。").lookFaint() }
        ForEach(entries) { entry in
            let title: String = [periodLabel(entry.period), entry.subject, entry.title].joined(separator: " ")
            Button(title) { model.open(entry.id) }
        }
    }
}

/// 科目ごとの議事録を、1 冊のノートのように続けてめくる
public struct BookPage: View {
    public init() {}

    @Environment(AppModel.self) private var model
    @State private var subject = ""
    @State private var page = 0

    public var body: some View {
        let pages = model.readableMinutes.filter { $0.subject == subject && !MinutesDigest.isDigest($0.id) }.sorted { $0.date < $1.date }
        VStack(spacing: 0) {
            ScrollView(.horizontal) { LookSegments(label: "科目", choices: model.settings.subjects.map { ($0, $0) }, selection: $subject) }
                .scrollIndicators(.hidden).defaultScrollAnchor(.center, for: .alignment).padding()
            if pages.isEmpty {
                LookEmpty("この科目の議事録はありません", systemImage: "book.closed")
            } else {
                TabView(selection: $page) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, minutes in
                        NotebookView(minutes: minutes).tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                Text("\(min(page + 1, pages.count)) / \(pages.count)").font(.look(.footnote)).lookFaint().padding(6)
            }
        }
        .onBackdrop()
        .navigationTitle("1 冊で読む")
        .onAppear { if subject.isEmpty { subject = model.settings.subjects.first ?? "" } }
        .onChange(of: subject) { page = 0 }
    }
}

/// 用語の索引
public struct TermIndexPage: View {
    public init() {}

    @Environment(AppModel.self) private var model
    /// nil の間は、作っている途中
    @State private var entries: [TermIndex.Entry]?
    @State private var query = ""

    public var body: some View {
        LookList(shown) { entry in
            DisclosureGroup("\(entry.term)（\(entry.lessons.count)）") {
                ForEach(entry.lessons, id: \.self) { id in
                    if let minutes = model.library.minutes[id] { lessonButton(minutes) }
                }
            }
        }
        .overlay {
            if entries == nil {
                ProgressView()
            } else if entries?.isEmpty == true {
                LookEmpty("まだ用語はありません", systemImage: "character.book.closed", description: Text("辞書の語と、カードの問いが、どの授業に出てきたかを並べます。"))
            }
        }
        .safeAreaInset(edge: .top) {
            TextField("用語を絞り込む", text: $query).lookField().padding(.horizontal).padding(.bottom, 6)
        }
        .navigationTitle("用語の索引")
        .task { await read() }
    }

    private var shown: [TermIndex.Entry] {
        let entries = self.entries ?? []
        return query.isEmpty ? entries : entries.filter { $0.term.contains(query) }
    }

    private func lessonButton(_ minutes: Minutes) -> some View {
        let title: String = [minutes.date.label, minutes.subject, minutes.title].joined(separator: " ")
        return Button(title) { model.open(minutes.id) }
    }

    private func read() async {
        var terms: [String] = model.settings.glossary.entries.map(\.word)
        terms += model.readableCards.map(\.front).filter { $0.count <= 12 }
        let words = terms, minutes = model.readableMinutes
        entries = await Task.detached(priority: .userInitiated) { TermIndex.build(terms: words, minutes: minutes) }.value
    }
}

/// いくつも選んで、まとめて消したり作り直したりする
public struct BulkEditor: View {
    public init() {}

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<String> = []
    @State private var confirmsDelete = false

    public var body: some View {
        NavigationStack {
            LookList(model.entries) { entry in
                Toggle(isOn: isChosen(entry.id)) {
                    Text(entry.title.isEmpty ? "（題名なし）" : entry.title)
                    Text([entry.date.label, periodLabel(entry.period), entry.subject].joined(separator: " "))
                }
            }
            .navigationTitle("まとめて選ぶ（\(chosen.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("閉じる") { dismiss() } }
                ToolbarItemGroup(placement: .bottomBar) {
                    Menu("作り直す", systemImage: "sparkles") { redoChoices }.disabled(chosen.isEmpty)
                    Spacer()
                    Button("消す", systemImage: "trash", role: .destructive) { confirmsDelete = true }.disabled(chosen.isEmpty)
                }
            }
            .confirmationDialog("\(chosen.count)件の議事録と録音を消しますか？", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("消す", role: .destructive) {
                    for id in chosen { model.delete(id) }
                    chosen = []
                    dismiss()
                }
            } message: {
                Text("保存先を選んでいれば、30日の間「ゴミ箱」に残ります。")
            }
        }
    }
}

extension BulkEditor {
    private func isChosen(_ id: String) -> Binding<Bool> {
        Binding(get: { chosen.contains(id) }, set: { isOn in
            if isOn { chosen.insert(id) } else { chosen.remove(id) }
        })
    }

    @ViewBuilder private var redoChoices: some View {
        let engines: [SummaryEngine] = SummaryEngine.allCases.filter { model.canSummarize(with: $0) }
        ForEach(engines) { engine in
            Button(engine.label + "で議事録を作り直す") { rewrite(with: engine) }
        }
        Button("文字起こしをやり直す") {
            for id in chosen where model.lessons.audioURL(id) != nil { model.processor.request(.transcribe, for: id) }
            dismiss()
        }
    }

    private func rewrite(with engine: SummaryEngine) {
        for id in chosen {
            guard let stage = model.lessons.lessons[id]?.stage, stage == .summarized || stage == .transcribed else { continue }
            model.processor.request(.summarize(engine), for: id)
        }
        dismiss()
    }
}

/// 同じ言葉がたくさん出てくる授業
struct RelatedList: View {
    let minutes: Minutes
    @Environment(AppModel.self) private var model
    @State private var related: [RelatedLessons.Related] = []

    var body: some View {
        let shown = related.filter { !model.isShut($0.id) }
        VStack(alignment: .leading, spacing: 8) {
            if !shown.isEmpty {
                LookHeading("関係のある授業")
                ForEach(shown) { item in
                    Button { model.open(item.minutes.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text([item.minutes.date.label, item.minutes.subject, item.minutes.title].joined(separator: " "))
                            Text(item.shared.joined(separator: "、")).font(.look(.caption)).lookFaint()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .task(id: minutes) {
            let found = await model.index.related(to: minutes, in: model.readableMinutes)
            if !Task.isCancelled { related = found }
        }
    }
}

/// 声か文字で聞くと、宿題、テスト、持ち物、授業の内容を答える
public struct QuickAskSheet: View {
    public init() {}

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var voice = VoiceQuery()
    @State private var question = ""
    @State private var answer: String?

    public var body: some View {
        NavigationStack {
            LookForm {
                Section {
                    HStack {
                        TextField("例: 先週の理科の宿題なに", text: $question).onSubmit(ask)
                        Button {
                            if voice.isListening {
                                voice.finish()
                            } else {
                                Task {
                                    do { try await voice.start() } catch { model.report(error) }
                                }
                            }
                        } label: {
                            Image(systemName: voice.isListening ? "mic.fill" : "mic").font(.look(.title2))
                        }
                        .foregroundStyle(voice.isListening ? Paper.record : Paper.accent)
                        .accessibilityLabel(voice.isListening ? "話し終えた" : "話して聞く")
                        .disabled(model.recorder.isActive)
                    }
                    IconButton("答えを見る", icon: "text.magnifyingglass", action: ask).disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                } footer: {
                    Text("宿題、テスト、持ち物、授業の内容について、「昨日」「先週」「来週の月曜」「この前」のように聞けます。手元の記録から答え、外には送りません。").lookFoot()
                }
                if let answer {
                    LookSection("答え") {
                        Text(answer).textSelection(.enabled)
                        IconButton("読み上げる", icon: "speaker.wave.2") { model.narrator.say(answer) }
                    }
                }
            }
            .navigationTitle("聞いて探す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
            .onChange(of: voice.text) { if !voice.text.isEmpty { question = voice.text } }
            .onChange(of: voice.finished) { if !question.isEmpty { ask() } }
            .onDisappear {
                voice.stop()
                model.narrator.stop()
            }
        }
    }

    private func ask() {
        let today = Day()
        let parsed = QuickAnswer.parse(question, subjects: model.settings.subjects, today: today)
        let homework = Array(model.library.homework.values), minutes = model.readableMinutes, timetable = model.settings.timetable
        Task {
            answer = await Task.detached(priority: .userInitiated) {
                QuickAnswer.answer(parsed, homework: homework, minutes: minutes, timetable: timetable, today: today)
            }.value
        }
    }
}
