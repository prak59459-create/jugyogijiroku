import MinutesCore
import MinutesLook
import MinutesModel
import MinutesNotebook
import SwiftUI

struct MinutesListView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var subject = ""
    /// 検索していない時は nil
    @State private var hits: [String: Search.Hit]?
    @FocusState private var isTyping: Bool
    @State private var digest: DigestSheet.Kind?
    @State private var showsEmphasis = false
    @State private var favoritesOnly = false
    /// 単元かタグで絞り込む
    @State private var group = ""
    @State private var showsOldYears = false
    @State private var page: ListPage?
    @State private var voice = VoiceQuery()
    @State private var asks = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.opened) {
                ForEach(groups, id: \.day) { group in
                    LookSection("\(String(group.day.year))年\(group.day.label)") {
                        ForEach(group.entries) { entry in EntryRow(entry: entry, hit: hits?[entry.id]).lookRow(isSelected: entry.id == model.opened) }
                    }
                }
            }
            .lookList()
            .overlay {
                if let hits, hits.isEmpty {
                    LookEmpty("見つかりませんでした", systemImage: "magnifyingglass", description: Text("「\(query)」のある議事録や文字起こしはありません。"))
                } else if model.library.minutes.isEmpty, model.entries.isEmpty {
                    LookEmpty("議事録はまだありません", systemImage: "book", description: Text("「今日」から授業を録音してください。"))
                }
            }
            .safeAreaBar(edge: .top, spacing: 0) { SearchField(text: $query, isFocused: $isTyping, voice: voice) }
            .navigationTitle("議事録")
            .toolbar {
                Picker("科目", selection: $subject) {
                    Text("全科目").tag("")
                    ForEach(model.settings.subjects, id: \.self) { Text($0).tag($0) }
                }
                Button { asks = true } label: { ToolIcon("聞いて探す", icon: "questionmark.bubble") }
                Menu { filters } label: { ToolIcon("絞り込む", icon: "line.3.horizontal.decrease.circle") }
                Menu { pages } label: { ToolIcon("見方", icon: "square.grid.2x2") }
                Menu { digests } label: { ToolIcon("まとめ", icon: "rectangle.stack") }
            }
            .sheet(item: digestChoice) { DigestSheet(kind: $0.kind) }
            .sheet(isPresented: $asks) { QuickAskSheet() }
            .sheet(item: $page) { PageSheet(page: $0) }
            .sheet(isPresented: $showsEmphasis) { EmphasisSheet() }
        } detail: {
            if let id = model.opened {
                MinutesDetailView(id: id).id(id)
            } else {
                LookEmpty("議事録を選んでください", systemImage: "book").onBackdrop()
            }
        }
        .task(id: query) { await search() }
        .task(id: model.library.minutes) { await model.meaning.prepare(Array(model.library.minutes.values)) }
        // 見つけた議事録を開いたら、キーボードをしまう
        .onChange(of: model.opened) { isTyping = false }
        .onChange(of: model.wantsSearch, initial: true) { focusSearch() }
    }

    @ViewBuilder private var filters: some View {
        Toggle("お気に入りだけ", systemImage: "star", isOn: $favoritesOnly)
        Toggle("前の学年も出す", systemImage: "archivebox", isOn: $showsOldYears)
        Picker("単元とタグ", selection: $group) {
            Text("すべて").tag("")
            ForEach(model.extras.units, id: \.self) { unit in Text("単元: " + unit).tag("unit:" + unit) }
            ForEach(model.extras.tags, id: \.self) { tag in Text("タグ: " + tag).tag("tag:" + tag) }
        }
    }

    @ViewBuilder private var pages: some View {
        Button("カレンダーで見る", systemImage: "calendar") { page = .calendar }
        Button("科目ごとに 1 冊で読む", systemImage: "book.closed") { page = .book }
        Button("用語の索引", systemImage: "character.book.closed") { page = .index }
        Button("まとめて選ぶ", systemImage: "checklist") { page = .bulk }
    }

    @ViewBuilder private var digests: some View {
        Button("テストに出る所", systemImage: "exclamationmark.bubble") { showsEmphasis = true }
        Button("単元のまとめを作る", systemImage: "books.vertical") { digest = .unit }
        Button("今週のまとめを作る", systemImage: "calendar") { digest = .week }
    }

    private var digestChoice: Binding<DigestChoice?> {
        Binding(get: { digest.map { DigestChoice(kind: $0) } }, set: { digest = $0?.kind })
    }

    /// 外付けのキーボードの ⌘F
    private func focusSearch() {
        guard model.wantsSearch else { return }
        model.wantsSearch = false
        // 画面が切り替わった後に選ぶ
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            isTyping = true
        }
    }

    private var groups: [(day: Day, entries: [AppModel.Entry])] {
        let start = SchoolYear.hiddenBefore(Day(), month: model.settings.schoolYearMonth)
        let shown = model.entries.filter { entry in
            let extra = model.extras[entry.id]
            // 探している時は、前の学年の分も出す
            guard hits != nil || showsOldYears || start.map({ entry.date >= $0 }) ?? true else { return false }
            guard !favoritesOnly || extra.favorite else { return false }
            if group.hasPrefix("unit:"), extra.unit != String(group.dropFirst(5)) { return false }
            if group.hasPrefix("tag:"), !extra.tags.contains(String(group.dropFirst(4))) { return false }
            return (subject.isEmpty || entry.subject == subject) && (hits?.keys.contains(entry.id) ?? true)
        }
        return Dictionary(grouping: shown, by: \.date).sorted { $0.key > $1.key }.map { (day: $0.key, entries: $0.value) }
    }

    // MARK: 検索

    private func search() async {
        let terms = Search.terms(query)
        guard !terms.isEmpty else {
            hits = nil
            return
        }
        // 入力の途中では探さない
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
        let minutes = model.library.minutes, attachments = model.attachments.items
        var found = await Task.detached(priority: .userInitiated) { () -> [String: Search.Hit] in
            var found = Search.find(terms, in: minutes)
            // 板書やプリントの写真、PDF、手書きの文字
            for (id, items) in attachments where found[id] == nil {
                guard let hit = Search.find(terms, in: AttachmentText.searchable(items)) else { continue }
                found[id] = Search.Hit(snippet: "写真・プリント: " + hit.snippet)
            }
            return found
        }.value
        if Task.isCancelled { return }
        hits = found
        // 文字起こしは、新しい授業から探して、見つかった分から出す
        let lessons = model.lessons.lessons.values.sorted { $0.startedAt > $1.startedAt }
        let files = lessons.compactMap { lesson in model.lessons.transcriptURL(lesson.id).map { (id: lesson.id, url: $0) } }
        for start in stride(from: 0, to: files.count, by: 100) {
            let part = Array(files.dropFirst(start).prefix(100))
            let spoken = await Task.detached(priority: .userInitiated) { Search.find(terms, inFiles: part) }.value
            if Task.isCancelled { return }
            found.merge(spoken) { minutes, _ in minutes }
            hits = found
        }
        // 言いかえでも見つかるように、意味の近い行も探す
        for item in await model.meaning.search(query, in: Array(minutes.values)) where found[item.id] == nil {
            found[item.id] = Search.Hit(snippet: "意味が近い: " + item.line)
        }
        if Task.isCancelled { return }
        hits = found
    }
}

/// 一覧の見方
private enum ListPage: String, Identifiable {
    case calendar, book, index, bulk
    var id: String { rawValue }
}

private struct PageSheet: View {
    let page: ListPage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if page == .bulk {
            BulkEditor()
        } else {
            NavigationStack {
                content.toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .calendar: CalendarPage()
        case .book: BookPage()
        case .index, .bulk: TermIndexPage()
        }
    }
}

private struct EmphasisSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            EmphasisPage().toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
        }
    }
}

/// シートに渡すための、まとめの種類
private struct DigestChoice: Identifiable {
    var kind: DigestSheet.Kind
    var id: String { kind == .unit ? "unit" : "week" }
}

/// 検索欄。.searchable の欄は、何も打っていない時に欄の外を押すと検索をやめてしまい、アプリのキーボードでは 1 文字も打てない。
private struct SearchField: View {
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    var voice: VoiceQuery
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 8) {
            LookIcon("magnifyingglass").allowsHitTesting(false)
            // 入りきらない説明は小さくされてしまうので、文字を大きくしている時は短くする
            TextField(textSize.isAccessibilitySize ? "検索" : "議事録と文字起こしを検索", text: $text)
                .focused(isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").padding(10).contentShape(.rect)
                }
                .buttonStyle(.plain).lookFaint().padding(.trailing, -10)
                .accessibilityLabel("検索の文字を消す")
            }
            // 話して探す
            Button {
                if voice.isListening {
                    voice.finish()
                } else {
                    Task {
                        do { try await voice.start() } catch { model.report(error) }
                    }
                }
            } label: {
                Image(systemName: voice.isListening ? "mic.fill" : "mic").padding(10).contentShape(.rect)
            }
            .buttonStyle(.plain).foregroundStyle(voice.isListening ? Paper.record : Paper.faint).padding(.trailing, -10)
            .accessibilityLabel(voice.isListening ? "話し終えた" : "話して探す")
            .disabled(model.recorder.isActive)
            .onChange(of: voice.text) { if !voice.text.isEmpty { text = voice.text } }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background { LookFieldBack().contentShape(.rect).onTapGesture { isFocused.wrappedValue = true } }
        .padding(.horizontal, 16).padding(.bottom, 8)
    }
}

private struct EntryRow: View {
    var entry: AppModel.Entry
    var hit: Search.Hit?
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WrapLayout(spacing: 8, lineSpacing: 2) {
                if model.extras[entry.id].favorite { LookIcon("star").foregroundStyle(Paper.named("orange")).accessibilityElement().accessibilityLabel("お気に入り") }
                SubjectLabel(subject: entry.subject)
                Text(periodLabel(entry.period)).lookFaint()
                if let unit = model.extras[entry.id].unit { Text(unit).lookFaint() }
                if model.library.minutes[entry.id]?.conflictOf != nil { Text("別の版").foregroundStyle(Paper.named("orange")) }
            }
            .font(.look(.subheadline))
            let isShut = model.isShut(entry.id)
            Text(entry.title.isEmpty ? "（題名なし）" : entry.title).font(.look(.headline))
            if isShut {
                LookLabel("開くまで、中身は出しません", icon: "lock.fill").font(.look(.subheadline)).lookFaint()
            } else if let hit {
                Text((hit.time.map { "\(Clock.text($0)) " } ?? "") + hit.snippet).font(.look(.subheadline)).lookFaint().lineCap(2)
            } else if let status = model.status(of: entry.id) {
                Text(status).font(.look(.subheadline)).lookFaint().lineCap(2)
            }
        }
        .padding(.vertical, 4)
    }
}
