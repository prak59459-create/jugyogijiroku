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

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.opened) {
                ForEach(groups, id: \.day) { group in
                    Section("\(String(group.day.year))年\(group.day.label)") {
                        ForEach(group.entries) { EntryRow(entry: $0, hit: hits?[$0.id]) }
                    }
                }
            }
            .overlay {
                if let hits, hits.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else if model.entries.isEmpty {
                    ContentUnavailableView("議事録はまだありません", systemImage: "book", description: Text("「今日」から授業を録音してください。"))
                }
            }
            .safeAreaBar(edge: .top, spacing: 0) { SearchField(text: $query, isFocused: $isTyping) }
            .navigationTitle("議事録")
            .toolbar {
                Picker("科目", selection: $subject) {
                    Text("全科目").tag("")
                    ForEach(model.settings.subjects, id: \.self) { Text($0).tag($0) }
                }
                Menu("まとめ", systemImage: "rectangle.stack") {
                    Button("テストに出る所", systemImage: "exclamationmark.bubble") { showsEmphasis = true }
                    Button("単元のまとめを作る", systemImage: "books.vertical") { digest = .unit }
                    Button("今週のまとめを作る", systemImage: "calendar") { digest = .week }
                }
            }
            .sheet(item: Binding(get: { digest.map { DigestChoice(kind: $0) } }, set: { digest = $0?.kind })) { DigestSheet(kind: $0.kind) }
            .sheet(isPresented: $showsEmphasis) {
                NavigationStack {
                    EmphasisPage().toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { showsEmphasis = false } } }
                }
            }
        } detail: {
            if let id = model.opened {
                MinutesDetailView(id: id).id(id)
            } else {
                ContentUnavailableView("議事録を選んでください", systemImage: "book")
            }
        }
        .task(id: query) { await search() }
        // 見つけた議事録を開いたら、キーボードをしまう
        .onChange(of: model.opened) { isTyping = false }
    }

    private var groups: [(day: Day, entries: [AppModel.Entry])] {
        let shown = model.entries.filter { (subject.isEmpty || $0.subject == subject) && (hits?.keys.contains($0.id) ?? true) }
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
        var found = model.library.minutes.compactMapValues { Search.find(terms, in: $0) }
        hits = found
        let files = model.lessons.lessons.keys.compactMap { id in model.lessons.transcriptURL(id).map { (id: id, url: $0) } }
        let spoken = await MinutesListView.search(terms, in: files)
        if Task.isCancelled { return }
        found.merge(spoken) { minutes, _ in minutes }
        hits = found
    }

    private nonisolated static func search(_ terms: [String], in files: [(id: String, url: URL)]) async -> [String: Search.Hit] {
        var found: [String: Search.Hit] = [:]
        for file in files {
            if Task.isCancelled { break }
            if let transcript = try? JSONFile.read(Transcript.self, at: file.url) { found[file.id] = Search.find(terms, in: transcript) }
        }
        return found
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

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").allowsHitTesting(false).accessibilityHidden(true)
            TextField("議事録と文字起こしを検索", text: $text)
                .focused(isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").padding(10).contentShape(.rect)
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).padding(.trailing, -10)
                .accessibilityLabel("検索の文字を消す")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background { Capsule().fill(.fill.tertiary).onTapGesture { isFocused.wrappedValue = true } }
        .padding(.horizontal, 16).padding(.bottom, 8)
    }
}

private struct EntryRow: View {
    var entry: AppModel.Entry
    var hit: Search.Hit?
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SubjectLabel(subject: entry.subject)
                Text(periodLabel(entry.period)).foregroundStyle(.secondary)
                if model.library.minutes[entry.id]?.conflictOf != nil { Text("別の版").foregroundStyle(.orange) }
            }
            .font(.subheadline)
            Text(entry.title.isEmpty ? "（題名なし）" : entry.title).font(.headline)
            if let hit {
                Text((hit.time.map { "\(Clock.text($0)) " } ?? "") + hit.snippet).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            } else if let status = model.status(of: entry.id) {
                Text(status).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }
}
