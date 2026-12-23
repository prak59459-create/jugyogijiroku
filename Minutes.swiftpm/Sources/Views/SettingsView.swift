import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("授業") {
                    NavigationLink("時間割") { TimetableEditor() }
                    NavigationLink("科目と議事録の項目") { TemplateList() }
                    NavigationLink("専門用語の辞書") { GlossaryEditor() }
                }
                Section {
                    Toggle("録音中に文字起こしを表示", isOn: $model.settings.liveTranscription)
                    Stepper("授業の終わりの\(model.settings.stopMargin)分後に止める", value: $model.settings.stopMargin, in: 0...30)
                } header: {
                    Text("録音")
                } footer: {
                    Text("時間割にない録音は90分で止まります。")
                }
                Section {
                    Toggle("触らない時は画面を暗くする", isOn: $model.settings.dimsWhenIdle)
                    Toggle("文字起こしと議事録は充電中だけ", isOn: $model.settings.onlyWhileCharging)
                } header: {
                    Text("電池")
                } footer: {
                    Text("録音や処理の間は、自動ロックの時間が過ぎても画面を消さず、代わりに真っ暗にします。暗い間は録音だけを続け、文字起こしは授業の後にします。触ると戻ります。")
                }
                Section {
                    LocalModelStatus(store: model.transcriber)
                    if model.transcriber.state == .ready { Toggle("「えー」「あのー」などを省く", isOn: $model.settings.omitsFillers) }
                } header: {
                    Text("文字起こし（\(model.transcriber.model.name)）")
                } footer: {
                    Text("モデルを入れると、授業の後の文字起こしが、iPadOS のものからこのモデルに変わります。音声は iPad の外に出ません。前の授業は、「その他」の「文字起こしをやり直す」で作り直せます。")
                }
                Section {
                    Picker("使う AI", selection: $model.settings.engine) {
                        ForEach(SummaryEngine.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("録音の後に自動で作る", isOn: $model.settings.autoSummary)
                } header: {
                    Text("議事録")
                } footer: {
                    Text("アプリを開いている間に作ります。OpenAI と Groq は、下の「外の AI」で API キーを入れると使えます。")
                }
                Section {
                    Picker("モデル", selection: $model.settings.writer) {
                        ForEach(WriterModel.allCases) { Text($0.model.name).tag($0) }
                    }
                    LocalModelStatus(store: model.writer)
                    if model.settings.writer == .lfm3 { Toggle("考えてから書く", isOn: $model.settings.thinks) }
                } header: {
                    Text("端末内の AI")
                } footer: {
                    switch model.settings.writer {
                    case .bonsai: Text("いちばん正確に書けるモデルです。その分、時間がかかります。")
                    case .lfm3: Text("軽いモデルです。「考えてから書く」と、時間はかかりますが、聞き間違いや締切の日付に強くなります。")
                    }
                }
                Section("外の AI") {
                    NavigationLink("OpenAI") { CloudSettings(engine: .openAI) }
                    NavigationLink("Groq") { CloudSettings(engine: .groq) }
                    NavigationLink("ChatGPT、Claude、Manus から読む (MCP)") { SyncSettings() }
                    NavigationLink("伏せる名前") { NamesEditor() }
                }
                Section {
                    Toggle("アプリのキーボードを使う", isOn: $model.settings.appKeyboard)
                } header: {
                    Text("キーボード")
                } footer: {
                    Text("Swift Playground では iPad のキーボードが出ないことがあるので、アプリの中のキーボードで打ちます。")
                }
                BackupSection()
                if !model.library.unreadable.isEmpty {
                    Section("読めなかったファイル") {
                        ForEach(model.library.unreadable, id: \.self) { Text($0) }
                    }
                }
            }
            .navigationTitle("設定")
        }
    }
}

private struct BackupSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let backup: BackupStore = model.backup
        Section {
            if let place = backup.place {
                LabeledContent("保存先", value: place)
                switch backup.state {
                case .restoring, .saving:
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(backup.state == .saving ? "保存しています" : "前のデータを戻しています")
                    }
                case .failed(let reason):
                    Text(reason).foregroundStyle(.red)
                case .idle:
                    if let date = backup.savedAt {
                        LabeledContent("最後に保存", value: date.formatted(.dateTime.month().day().hour().minute()))
                    }
                }
                Button("今すぐ保存") { backup.saveNow() }
            }
            FolderButton(title: backup.place == nil ? "保存先を選ぶ" : "保存先を変える")
        } header: {
            Text("データの保存")
        } footer: {
            Text("変わるたびに、「ファイル」の中の「授業議事録」にも自動で保存します。アプリを入れ直した時や新しい iPad では、そのフォルダを選ぶと元に戻ります。消したものは、30日の間「ゴミ箱」に残ります。")
        }
    }
}

/// 端末内のモデルの状態と、入れる・消す操作
struct LocalModelStatus: View {
    var store: ModelStore
    @Environment(AppModel.self) private var model
    @State private var confirmsDelete = false

    var body: some View {
        let size = ByteCountFormatStyle(style: .file).format(store.model.bytes)
        switch store.state {
        case .missing:
            Button("モデルを入れる（\(size)）") { store.install() }
            Link("利用条件", destination: store.model.page)
        case .downloading(let ratio):
            ProgressView(value: ratio) { Text("ダウンロード中 \(Int(ratio * 100))%（アプリを開いたままにしてください）") }
            Button("やめる") { store.cancel() }
        case .verifying:
            HStack(spacing: 10) {
                ProgressView()
                Text("壊れていないか確かめています")
            }
        case .converting(let ratio):
            ProgressView(value: ratio) { Text("使える形に変えています \(Int(ratio * 100))%（アプリを開いたままにしてください）") }
        case .ready:
            HStack {
                Label("入っています", systemImage: "checkmark.circle.fill")
                Spacer()
                Button("消す", role: .destructive) { confirmsDelete = true }
            }
            .confirmationDialog("モデルを消しますか？", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("消す", role: .destructive) { model.delete(store) }
            } message: {
                Text("文字起こしと議事録は消えません。使う時は、もう一度ダウンロードします。")
            }
        case .failed(let reason):
            Text(reason).foregroundStyle(.red)
            Button("もう一度") { store.install() }
        }
    }
}

// MARK: 時間割

private struct TimetableEditor: View {
    @Environment(AppModel.self) private var model
    /// 月曜から土曜
    private let weekdays = [2, 3, 4, 5, 6, 7]

    var body: some View {
        @Bindable var model = model
        let periods = model.settings.timetable.periods
        Form {
            Section {
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Text("")
                        ForEach(weekdays, id: \.self) { Text(Day.weekdayNames[$0 - 1]).font(.headline).frame(maxWidth: .infinity) }
                    }
                    ForEach(periods) { period in
                        GridRow {
                            Text("\(period.number)").font(.headline)
                            ForEach(weekdays, id: \.self) { cell(weekday: $0, period: period.number) }
                        }
                    }
                }
                .buttonStyle(.borderless)
            }
            Section("時間") {
                ForEach($model.settings.timetable.periods) { $period in
                    HStack {
                        Text("\(period.number)時間目")
                        Spacer()
                        TimePicker(minutes: $period.start)
                        Text("–")
                        TimePicker(minutes: $period.end)
                    }
                }
                Stepper("1日\(periods.count)時間", value: Binding(get: { periods.count }, set: setCount), in: 1...10)
            }
        }
        .navigationTitle("時間割")
    }

    private func cell(weekday: Int, period: Int) -> some View {
        let subject = model.settings.timetable[weekday, period]
        return Menu {
            ForEach(model.settings.subjects, id: \.self) { name in
                Button(name) { model.settings.timetable[weekday, period] = name }
            }
            Divider()
            Button("なし") { model.settings.timetable[weekday, period] = "" }
        } label: {
            Text(subject.isEmpty ? "–" : subject)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Paper.rule.opacity(subject.isEmpty ? 0.3 : 0.8), in: .rect(cornerRadius: 8))
        }
        .tint(Paper.ink)
    }

    private func setCount(_ count: Int) {
        var periods = model.settings.timetable.periods
        while periods.count > count { periods.removeLast() }
        while periods.count < count {
            let start = min((periods.last?.end ?? 520) + 10, 23 * 60)
            periods.append(.init(number: periods.count + 1, start: start, end: min(start + 50, 24 * 60 - 1)))
        }
        model.settings.timetable.periods = periods
    }
}

/// 0時からの分を時刻として選ぶ
private struct TimePicker: View {
    @Binding var minutes: Int

    var body: some View {
        DatePicker("", selection: Binding(
            get: { Day.calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date() },
            set: { minutes = Timetable.minutes(of: $0) }), displayedComponents: .hourAndMinute)
            .labelsHidden()
    }
}

// MARK: 科目

private struct TemplateList: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                ForEach($model.settings.templates) { $template in
                    NavigationLink {
                        TemplateEditor(template: $template)
                    } label: {
                        VStack(alignment: .leading) {
                            SubjectLabel(subject: template.subject)
                            Text(template.sections.joined(separator: "、")).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { model.settings.templates.remove(atOffsets: $0) }
                HStack {
                    TextField("科目を足す", text: $name).onSubmit(add)
                    Button("足す", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("どの科目にも、要点、授業の流れ、質疑応答、宿題、テスト範囲、次回、AIの補足が入ります。")
            }
        }
        .navigationTitle("科目と議事録の項目")
    }

    private func add() {
        let subject = name.trimmingCharacters(in: .whitespaces)
        guard !subject.isEmpty, !model.settings.subjects.contains(subject) else { return }
        model.settings.templates.append(SubjectTemplate(subject: subject, sections: ["重要語句"]))
        name = ""
    }
}

private struct TemplateEditor: View {
    @Binding var template: SubjectTemplate
    @State private var name = ""

    var body: some View {
        Form {
            Section {
                ForEach(template.sections, id: \.self) { Text($0) }
                    .onDelete { template.sections.remove(atOffsets: $0) }
                    .onMove { template.sections.move(fromOffsets: $0, toOffset: $1) }
                HStack {
                    TextField("項目を足す", text: $name).onSubmit(add)
                    Button("足す", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("次に作る議事録から変わります。")
            }
        }
        .navigationTitle(template.subject)
        .toolbar { EditButton() }
    }

    private func add() {
        let section = name.trimmingCharacters(in: .whitespaces)
        guard !section.isEmpty, !template.sections.contains(section) else { return }
        template.sections.append(section)
        name = ""
    }
}

// MARK: 用語

private struct GlossaryEditor: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                ForEach($model.settings.glossary.entries) { $entry in
                    HStack(spacing: 16) {
                        TextField("正しい語", text: $entry.word)
                        TextField("聞き間違い（、で区切る）", text: Binding(
                            get: { entry.misheard.joined(separator: "、") },
                            set: { entry.misheard = $0.components(separatedBy: "、") }))
                        Picker("科目", selection: $entry.subject) {
                            Text("全科目").tag("")
                            ForEach(model.settings.subjects, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                    }
                }
                .onDelete { model.settings.glossary.entries.remove(atOffsets: $0) }
                Button("用語を足す", systemImage: "plus") { model.settings.glossary.entries.append(GlossaryEntry(word: "")) }
            } footer: {
                Text("正しい語は、文字起こしと議事録の手がかりになります。聞き間違いを書くと、文字起こしで見つけた時に正しい語へ直します。")
            }
        }
        .navigationTitle("専門用語の辞書")
    }
}

// MARK: 名前

private struct NamesEditor: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""

    var body: some View {
        let entries = model.library.names.entries.filter(\.active)
        Form {
            Section {
                ForEach(entries) { entry in
                    HStack {
                        Text(entry.text)
                        Spacer()
                        Text(entry.detected ? "自動 → ［名前\(entry.number)］" : "［名前\(entry.number)］").foregroundStyle(.secondary)
                    }
                }
                .onDelete { offsets in
                    let numbers = offsets.map { entries[$0].number }
                    model.attempt { try model.library.updateNames { names in numbers.forEach { names.remove($0) } } }
                }
                HStack {
                    TextField("名前を足す", text: $name).onSubmit(add)
                    Button("足す", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("端末の外に送る議事録では、ここの語を［名前1］のように置き換えます。「さん」や「先生」が付いた名前、メールアドレス、電話番号は自動で足します。")
            }
        }
        .navigationTitle("伏せる名前")
    }

    private func add() {
        model.attempt { try model.library.updateNames { $0.add(name) } }
        name = ""
    }
}

// MARK: OpenAI、Groq

private struct CloudSettings: View {
    let engine: SummaryEngine
    @Environment(AppModel.self) private var model
    @State private var key = ""
    @State private var hasKey: Bool

    init(engine: SummaryEngine) {
        self.engine = engine
        _hasKey = State(initialValue: engine.key.flatMap(Keychain.read) != nil)
    }

    var body: some View {
        @Bindable var model = model
        let name = engine == .groq ? $model.settings.groqModel : $model.settings.openAIModel
        Form {
            Section {
                if hasKey {
                    HStack {
                        Label("API キーを保存しています", systemImage: "key.fill")
                        Spacer()
                        Button("消す", role: .destructive) { save("") }
                    }
                } else {
                    SecureField("API キー", text: $key).onSubmit { save(key) }
                    Button("保存") { save(key) }.disabled(key.isEmpty)
                    if let page { Link("API キーを作るページを開く", destination: page) }
                }
                TextField("モデル", text: name).autocorrectionDisabled().textInputAutocapitalization(.never)
            } footer: {
                Text("文字起こしを、名前を伏せてから \(engine.label) に送ります。音声は送りません。\(cost)")
            }
            Section {
                Toggle("録音の後の議事録を \(engine.label) で作る", isOn: isChosen)
            }
            .disabled(!hasKey)
        }
        .navigationTitle(engine.label)
    }

    /// 録音の後に、この AI で作るかどうか
    private var isChosen: Binding<Bool> {
        Binding(get: { model.settings.engine == engine }, set: { model.settings.engine = $0 ? engine : .local })
    }

    private var page: URL? {
        URL(string: engine == .groq ? "https://console.groq.com/keys" : "https://platform.openai.com/api-keys")
    }

    private var cost: String {
        engine == .groq
            ? "無料の枠で使えます。1分に送れる長さが決まっているので、長い授業は分けて送り、数分かかります。Groq の規約で、使えるのは18歳以上です。"
            : "使った分の料金が OpenAI からかかります。"
    }

    private func save(_ value: String) {
        guard let item = engine.key else { return }
        model.attempt { try Keychain.write(item, value.trimmingCharacters(in: .whitespacesAndNewlines)) }
        key = ""
        hasKey = Keychain.read(item) != nil
    }
}

// MARK: MCP

private struct SyncSettings: View {
    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var password = ""
    @State private var isBusy = false
    @State private var failure: String?
    @State private var grants: [SyncClient.Grant] = []

    var body: some View {
        Form {
            if model.isPaired { paired } else { pairing }
            if let failure { Text(failure).foregroundStyle(.red) }
        }
        .disabled(isBusy)
        .overlay { if isBusy { ProgressView() } }
        .navigationTitle("MCP")
        .task(id: model.isPaired) {
            address = model.settings.serverURL?.absoluteString ?? ""
            await loadGrants()
        }
    }

    private var pairing: some View {
        Section {
            TextField("サーバーの URL", text: $address)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("パスワード（OWNER_PASSWORD）", text: $password)
            Button("つなぐ") {
                run {
                    try await model.connect(to: address, password: password)
                    password = ""
                }
            }
            .disabled(address.isEmpty || password.isEmpty)
        } footer: {
            Text("server フォルダを Cloudflare に置いてからつなぎます。議事録と宿題は、名前を伏せてサーバーにも保存されます。録音と文字起こしは送りません。")
        }
    }

    @ViewBuilder private var paired: some View {
        Section {
            LabeledContent("AI に登録する URL") { Text(mcpURL).textSelection(.enabled) }
            Button("URL をコピー", systemImage: "doc.on.doc") { UIPasteboard.general.string = mcpURL }
        } footer: {
            Text("ChatGPT、Claude、Manus の「コネクタ」に、この URL を登録します。")
        }
        Section("同期") {
            if model.isSyncing {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("同期しています")
                }
            } else if let problem = model.syncProblem {
                Text(problem).foregroundStyle(.red)
            } else if let date = model.lastSync {
                Text("最後の同期: \(date.formatted(date: .omitted, time: .standard))")
            }
            Button("今すぐ同期") { run { await model.sync() } }
        }
        Section("つながっている AI") {
            if grants.isEmpty { Text("ありません").foregroundStyle(.secondary) }
            ForEach(grants) { grant in
                HStack {
                    Text(grant.clientName ?? "名前のない AI")
                    Spacer()
                    Button("切断", role: .destructive) {
                        run {
                            try await model.client?.revokeGrant(grant.id)
                            await loadGrants()
                        }
                    }
                }
            }
        }
        Section {
            Button("この iPad の登録を解除", role: .destructive) { run { await model.disconnect() } }
        } footer: {
            Text("サーバーの議事録は消えません。")
        }
    }

    private var mcpURL: String { model.settings.serverURL?.appending(path: "mcp").absoluteString ?? "" }

    private func loadGrants() async {
        guard let client = model.client else { return grants = [] }
        do {
            grants = try await client.grants()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        isBusy = true
        failure = nil
        Task {
            do { try await action() } catch { failure = error.localizedDescription }
            isBusy = false
        }
    }
}
