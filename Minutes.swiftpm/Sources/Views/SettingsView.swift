import MinutesCore
import MinutesLook
import MinutesModel
import MinutesNotebook
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.settingsPath) {
            LookForm {
                Section {
                    PageLink("着せかえ", icon: "paintpalette", page: .look, value: model.settings.design.name)
                }
                LookSection("授業") {
                    PageLink("時間割", icon: "calendar", page: .timetable)
                    PageLink("科目と議事録の項目", icon: "books.vertical", page: .templates)
                    PageLink("専門用語の辞書", icon: "character.book.closed", page: .glossary)
                }
                LookSection("録音") {
                    PageLink("録音のしかた", icon: "mic.fill", page: .recording, value: model.settings.bell.label)
                    PageLink("置き場所テスト", icon: "ear", page: .placement)
                }
                Section {
                    Toggle("触らない時は画面を暗くする", isOn: $model.settings.dimsWhenIdle)
                    Toggle("文字起こしと議事録は充電中だけ", isOn: $model.settings.onlyWhileCharging)
                } header: {
                    LookCaption("電池")
                } footer: {
                    Text("録音や処理の間は、自動ロックの時間が過ぎても画面を消さず、代わりに真っ暗にします。暗い間は録音だけを続け、文字起こしは授業の後にします。触ると戻ります。").lookFoot()
                }
                Section {
                    Picker("使う AI", selection: $model.settings.engine) {
                        ForEach(SummaryEngine.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("録音の後に自動で作る", isOn: $model.settings.autoSummary)
                    PageLink("議事録の書き方", icon: "pencil", page: .writing, value: model.settings.minutesLength.label)
                    PageLink("先生の声と言葉", icon: "person.wave.2", page: .teachers)
                    PageLink("端末内の AI のモデル", icon: "cpu", page: .models, value: installed)
                } header: {
                    LookCaption("文字起こしと議事録")
                } footer: {
                    Text("アプリを開いている間に作ります。OpenAI と Groq は、下の「外の AI」で API キーを入れると使えます。").lookFoot()
                }
                LookSection("外の AI") {
                    PageLink("OpenAI", icon: "cloud", page: .openAI)
                    PageLink("Groq", icon: "cloud", page: .groq)
                    PageLink("Gemini", icon: "cloud", page: .gemini)
                    PageLink("ChatGPT、Claude、Manus から読む (MCP)", icon: "link", page: .mcp)
                    PageLink("伏せる名前", icon: "eye.slash", page: .names)
                    Toggle("送る前に、文を見て名前を確かめる", isOn: $model.settings.confirmsSending)
                }
                Section {
                    Toggle("アプリを開く時に鍵をかける", isOn: $model.settings.locksApp)
                } header: {
                    LookCaption("鍵")
                } footer: {
                    Text("Touch ID か、iPad のパスコードで開きます。議事録の「その他」から、授業ごとにもかけられます。鍵はこの iPad の画面で隠すためのもので、MCP でつないだ AI からは読めます。").lookFoot()
                }
                Section {
                    Picker("紙", selection: $model.settings.ruling) {
                        ForEach(Ruling.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("文字の大きさ", selection: $model.settings.noteSize) {
                        ForEach(NoteTextSize.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("行の間", selection: $model.settings.lineGap) {
                        ForEach(NoteLineGap.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("難しい漢字に読みを付ける", isOn: $model.settings.showsReadings)
                } header: {
                    LookCaption("議事録の見た目")
                } footer: {
                    Text("紙は印刷にも使います。読みは、常用漢字にない漢字の言葉だけに、（）で小さく付けます。").lookFoot()
                }
                Section {
                    Toggle("アプリのキーボードを使う", isOn: $model.settings.appKeyboard)
                } header: {
                    LookCaption("キーボード")
                } footer: {
                    Text("Swift Playground では iPad のキーボードが出ないことがあるので、アプリの中のキーボードで打ちます。").lookFoot()
                }
                BackupSection()
                LookSection("この iPad") {
                    PageLink("容量", icon: "internaldrive", page: .storage)
                    PageLink("前の日に戻す", icon: "clock.arrow.circlepath", page: .history)
                    PageLink("うまく動かない時", icon: "stethoscope", page: .device)
                    Button("最初の案内を見る") { model.showsWelcome = true }
                }
                if !model.library.unreadable.isEmpty {
                    LookSection("読めなかったファイル") {
                        ForEach(model.library.unreadable, id: \.self) { Text($0) }
                    }
                }
            }
            .navigationTitle("設定")
            .navigationDestination(for: SettingsPage.self) { page in
                switch page {
                case .look: LookPage()
                case .timetable: TimetableEditor()
                case .templates: TemplateList()
                case .glossary: GlossaryEditor()
                case .recording: RecordingSettings()
                case .placement: PlacementPage()
                case .shortcut: ShortcutGuide()
                case .models: ModelsPage()
                case .openAI: CloudSettings(engine: .openAI)
                case .groq: CloudSettings(engine: .groq)
                case .gemini: CloudSettings(engine: .gemini)
                case .writing: WritingSettings()
                case .mcp: SyncSettings()
                case .names: NamesEditor()
                case .storage: StoragePage()
                case .history: SnapshotPage()
                case .device: DevicePage()
                case .teachers: TeachersPage()
                }
            }
        }
    }

    private var installed: String {
        let count = model.models.filter { $0.state == .ready }.count
        return count == 0 ? "入っていません" : "\(count)個"
    }
}

/// 設定のページへ進む行
private struct PageLink: View {
    var title: String
    var icon: String
    var page: SettingsPage
    /// 今の設定
    var value: String?

    init(_ title: String, icon: String, page: SettingsPage, value: String? = nil) {
        self.title = title
        self.icon = icon
        self.page = page
        self.value = value
    }

    var body: some View {
        NavigationLink(value: page) {
            HStack(spacing: 12) {
                LookLabel(title, icon: icon)
                Spacer(minLength: 0)
                if let value { Text(value).lookFaint() }
            }
        }
    }
}

private struct BackupSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let backup: BackupStore = model.backup
        main(backup)
        if backup.place != nil { second(model.mirror) }
    }

    /// もう 1 か所の保存先
    private func second(_ mirror: BackupStore) -> some View {
        Section {
            if let place = mirror.place {
                LabeledContent("もう1か所の保存先", value: place)
                if case .failed(let reason) = mirror.state {
                    Text(reason).foregroundStyle(Paper.record)
                } else if mirror.state == .saving {
                    Text("保存しています").lookFaint()
                } else if let date = mirror.savedAt {
                    LabeledContent("最後の保存", value: date.formatted(.dateTime.month().day().hour().minute()))
                }
                Button("もう1か所への保存をやめる") { model.attempt { try mirror.forget() } }
            }
            FolderButton(title: mirror.place == nil ? "もう1か所にも保存する" : "もう1か所の保存先を変える", isMirror: true)
        } footer: {
            Text("「このiPad内」と「iCloud Drive」のように場所を分けると、片方がなくなっても残ります。").lookFoot()
        }
    }

    private func main(_ backup: BackupStore) -> some View {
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
                    Text(reason).foregroundStyle(Paper.record)
                case .idle:
                    if let date = backup.savedAt {
                        LabeledContent("最後に保存", value: date.formatted(.dateTime.month().day().hour().minute()))
                    }
                }
                Button("今すぐ保存") { backup.saveNow() }
                if backup.isRehearsing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("別の場所に戻して、確かめています")
                    }
                } else {
                    Button("元に戻せるか確かめる") { rehearse() }
                    if let rehearsal = backup.rehearsal {
                        LookLabel("\(rehearsal.date.formatted(.dateTime.month().day())): \(rehearsal.label)", icon: rehearsal.isGood ? "checkmark.circle" : "exclamationmark.triangle")
                            .foregroundStyle(rehearsal.isGood ? Paper.faint : Paper.record)
                    }
                }
            }
            FolderButton(title: backup.place == nil ? "保存先を選ぶ" : "保存先を変える")
        } header: {
            LookCaption("データの保存")
        } footer: {
            Text("変わるたびに、「ファイル」の中の「授業議事録」にも自動で保存します。アプリを入れ直した時や新しい iPad では、そのフォルダを選ぶと元に戻ります。消したものは、30日の間「ゴミ箱」に残ります。元に戻せるかは、\(BackupRehearsal.interval)日ごとに自動でも確かめます。").lookFoot()
        }
    }

    private func rehearse() {
        Task {
            do { try await model.backup.rehearse() } catch { model.report(error) }
        }
    }
}

// MARK: 録音

private struct RecordingSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        LookForm {
            Section {
                Picker("授業が始まる時", selection: $model.settings.bell) {
                    ForEach(Bell.Mode.allCases) { Text($0.label).tag($0) }
                }
            } footer: {
                Text("時間割の授業が始まる時刻に、録音するかを聞くか、自動で録音を始めます。アプリを開いている間だけ働きます。自動で始める時は、アプリを開いたまま置いておくと、画面を暗くして待ちます。").lookFoot()
            }
            Section {
                Toggle("録音中に文字起こしを表示", isOn: $model.settings.liveTranscription)
                LookStepper("授業の終わりの\(model.settings.stopMargin)分後に止める", value: $model.settings.stopMargin, in: 0...30)
                Toggle("授業が早く終わったら、書くのを休む", isOn: $model.settings.restsWhenQuiet)
            } footer: {
                Text("時間割にない録音は90分で止まります。授業の終わりが近いのに5分以上声がしない時は、録音を書くのを休み、電池と容量を節約します。また声がしたら、その8秒前から続きを書きます。").lookFoot()
            }
            Section {
                Toggle("休み時間の会話を外す", isOn: $model.settings.omitsBreaks)
            } footer: {
                Text("授業が始まる前と終わった後の会話を、議事録に使いません。文字起こしの画面では、隠しておき、見ることもできます。").lookFoot()
            }
            Section {
                NavigationLink("置き場所テスト", value: SettingsPage.placement)
                NavigationLink("ショートカットで取り込む", value: SettingsPage.shortcut)
            } footer: {
                Text("2 台の iPad で録った時は、議事録の画面の「その他」>「ほかの録音と合わせる」で、よく聞こえる方の声を使えます。").lookFoot()
            }
        }
        .navigationTitle("録音のしかた")
    }
}

/// 置く場所ごとに 10 秒ずつ録って、声の聞こえ方を比べる
private struct PlacementPage: View {
    @Environment(AppModel.self) private var model
    @State private var delay = 10

    var body: some View {
        let test: PlacementTest = model.placement
        LookForm {
            Section {
                Text(PlacementScore.sentence).font(.look(.title3))
            } header: {
                LookCaption("試し方")
            } footer: {
                Text("場所を選ぶと、待ってから「ポン」と鳴って、\(PlacementTest.seconds)秒録ります。その間に iPad を置き、先生の立つ所から、上の文をふつうの声で読んでください。もう一度鳴ったら終わりです。授業中なら、読まずに先生の声を録っても点数が出ます。").lookFoot()
            }
            Section {
                Picker("録り始めるまで", selection: $delay) {
                    Text("すぐ").tag(0)
                    Text("10秒後").tag(10)
                    Text("20秒後").tag(20)
                }
                ForEach(PlacementTest.places, id: \.self) { place in
                    PlacementRow(place: place, test: test, delay: delay)
                }
                if let problem = test.problem { Text(problem).foregroundStyle(Paper.record) }
            } footer: {
                Text("点数は、声と、いつも鳴っている音との差と、読んだ文がどれだけ正しく文字になったかで決めます。60点より低い所では、聞き間違いが目立って増えます。").lookFoot()
            }
        }
        .navigationTitle("置き場所テスト")
        .onDisappear { test.stop() }
    }
}

private struct PlacementRow: View {
    var place: String
    var test: PlacementTest
    var delay: Int

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(place).font(.look(.headline))
                    if test.best == place { LookLabel("いちばんよく聞こえます", icon: "star.fill").font(.look(.caption)).foregroundStyle(Paper.named("orange")) }
                }
                if test.place == place {
                    Text(progress).foregroundStyle(Paper.record)
                } else if let score = test.score(of: place) {
                    Text("\(score.points)点　\(score.advice)").lookFaint()
                    if let reading = score.reading { Text("読んだ文の \(Int(reading * 100))% が正しく文字になりました。").font(.look(.footnote)).lookFaint() }
                }
            }
            Spacer(minLength: 0)
            if test.place == place {
                Button("やめる") { test.stop() }.buttonStyle(.look)
            } else {
                Button(test.score(of: place) == nil ? "試す" : "もう一度") { test.start(place, after: delay) }
                    .buttonStyle(.look).disabled(test.state != .idle)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var progress: String {
        switch test.state {
        case .waiting(let left): "\(left)秒後に録り始めます"
        case .recording(let left): "録っています（あと\(left)秒）"
        case .measuring: "点数を出しています"
        case .idle: ""
        }
    }
}

/// ボイスメモの共有ボタンから、1 回のタップで取り込めるようにする
private struct ShortcutGuide: View {
    @Environment(AppModel.self) private var model

    private let steps = [
        "下のボタンで「ショートカット」アプリを開き、新しいショートカットを作ります。名前は「授業に入れる」にします。",
        "上の「i」から「共有シートに表示」をオンにし、受け取るものを「メディア」と「ファイル」にします。",
        "アクション「ファイルを保存」を足し、「保存先を尋ねる」をオフにします。",
        "保存先に、「ファイル」の「授業議事録」の中の「取り込み」フォルダを選びます。",
        "ボイスメモで録音を開き、共有ボタンから「授業に入れる」を押します。",
    ]

    var body: some View {
        LookForm {
            if model.backup.place == nil {
                Section {
                    FolderButton(title: "保存先を選ぶ")
                } footer: {
                    Text("先にデータの保存先を選ぶと、その中に「取り込み」フォルダができます。").lookFoot()
                }
            }
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(index + 1)").font(.look(.headline)).monospacedDigit()
                        Text(step)
                    }
                }
                if let url = URL(string: "shortcuts://create-shortcut") {
                    Link(destination: url) { LookLabel("「ショートカット」で作る", icon: "square.2.layers.3d") }
                }
            } header: {
                LookCaption("作り方（初めの 1 回だけ）")
            } footer: {
                Text("「取り込み」フォルダに入れた録音や動画は、このアプリを開いた時に自動で取り込みます。時間割でどの授業か分からない時だけ、選んでもらいます。取り込んだ後のファイルは、保存先の「ゴミ箱」に移します。").lookFoot()
            }
        }
        .navigationTitle("ショートカットで取り込む")
    }
}

// MARK: 時間割

/// 0時からの分を時刻として選ぶ
struct TimePicker: View {
    var name: String
    @Binding var minutes: Int

    var body: some View {
        DatePicker(name, selection: Binding(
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
        LookForm {
            Section {
                ForEach($model.settings.templates) { $template in
                    NavigationLink {
                        TemplateEditor(template: $template)
                    } label: {
                        VStack(alignment: .leading) {
                            SubjectLabel(subject: template.subject)
                            Text(template.sections.joined(separator: "、")).font(.look(.subheadline)).lookFaint()
                        }
                    }
                }
                .onDelete { model.settings.templates.remove(atOffsets: $0) }
                HStack {
                    TextField("科目を足す", text: $name).onSubmit(add)
                    Button("足す", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("どの科目にも、要点、授業の流れ、質疑応答、宿題、テスト範囲、次回、AIの補足が入ります。").lookFoot()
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
        LookForm {
            Section {
                ForEach(template.sections, id: \.self) { Text($0) }
                    .onDelete { template.sections.remove(atOffsets: $0) }
                    .onMove { template.sections.move(fromOffsets: $0, toOffset: $1) }
                HStack {
                    TextField("項目を足す", text: $name).onSubmit(add)
                    Button("足す", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("次に作る議事録から変わります。").lookFoot()
            }
            Section {
                TextField("例: 実験の手順を番号付きで書いて", text: Binding(get: { template.request ?? "" }, set: { template.request = $0.isEmpty ? nil : $0 }), axis: .vertical)
            } header: {
                LookCaption("この科目の、AI への頼み方")
            }
            LookSection("時間割や一覧での見た目") {
                LabeledContent("今の見た目") { SubjectLabel(subject: template.subject) }
                Picker("色", selection: color) {
                    Text("自動").tag("")
                    ForEach(SubjectColor.all) { item in
                        Label { Text(item.label) } icon: { Image(systemName: "circle.fill").foregroundStyle(item.color) }.tag(item.id)
                    }
                }
                Picker("アイコン", selection: icon) {
                    Text("自動").tag(TemplateEditor.automatic)
                    Text("丸だけ").tag("")
                    ForEach(SubjectIcon.all) { item in LookLabel(item.label, icon: item.id).tag(item.id) }
                }
            }
            .pickerStyle(.navigationLink)
        }
        .navigationTitle(template.subject)
        .toolbar { EditButton() }
    }

    /// アイコンを科目の名前から決める時の、選択肢の値
    private static let automatic = "auto"

    private var color: Binding<String> {
        Binding(get: { template.color ?? "" }, set: { template.color = $0.isEmpty ? nil : $0 })
    }

    private var icon: Binding<String> {
        Binding(get: { template.icon ?? TemplateEditor.automatic }, set: { template.icon = $0 == TemplateEditor.automatic ? nil : $0 })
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
    @State private var isImporting = false
    @State private var isChoosingLists = false

    var body: some View {
        @Bindable var model = model
        LookForm {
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
                IconButton("用語を足す", icon: "plus") { model.settings.glossary.entries.append(GlossaryEntry(word: "")) }
            } footer: {
                Text("正しい語は、文字起こしと議事録の手がかりになります。聞き間違いを書くと、文字起こしで見つけた時に正しい語へ直します。").lookFoot()
            }
        }
        .navigationTitle("専門用語の辞書")
        .toolbar {
            Menu {
                Button("目次や単元の名前から足す", systemImage: "doc.on.clipboard") { isImporting = true }
                Button("教科書によく出る用語を入れる", systemImage: "books.vertical") { isChoosingLists = true }
            } label: {
                ToolIcon("まとめて足す", icon: "text.badge.plus")
            }
        }
        .sheet(isPresented: $isImporting) { TermImport() }
        .sheet(isPresented: $isChoosingLists) { TermLists() }
    }
}

/// 目次や単元の名前を貼って、出てきそうな用語をまとめて足す
private struct TermImport: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var subject = ""
    @State private var candidates: [String] = []
    @State private var chosen: Set<String> = []
    @State private var isAsking = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            LookForm {
                Section {
                    TextField("目次や単元の名前を貼る", text: $text, axis: .vertical).lineLimit(4...12)
                    SubjectPicker(subject: $subject)
                    IconButton("用語を取り出す", icon: "text.magnifyingglass") { add(TermExtractor.terms(in: text, known: known)) }
                        .disabled(text.isEmpty)
                    IconButton("AI に、出てきそうな用語を考えさせる", icon: "sparkles") { ask() }
                        .disabled(text.isEmpty || isAsking)
                    if isAsking { ProgressView() }
                    if let problem { Text(problem).foregroundStyle(Paper.record) }
                } footer: {
                    Text("教科書の目次の写真から文字をコピーして貼ることもできます。AI は端末の中で考え、外には送りません（外の AI を選んでいる時は、その AI に送ります）。").lookFoot()
                }
                if !candidates.isEmpty {
                    LookSection("足す用語（\(chosen.count)）") {
                        ForEach(candidates, id: \.self) { word in
                            Toggle(word, isOn: Binding(get: { chosen.contains(word) }, set: { if $0 { chosen.insert(word) } else { chosen.remove(word) } }))
                        }
                    }
                }
            }
            .navigationTitle("目次から用語を足す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("足す") {
                        model.settings.glossary.add(candidates.filter { chosen.contains($0) }, subject: subject)
                        dismiss()
                    }
                    .disabled(chosen.isEmpty)
                }
            }
            .onAppear { if subject.isEmpty { subject = model.settings.subjects.first ?? "" } }
        }
    }

    private var known: Set<String> { Set(model.settings.glossary.words(for: subject)) }

    private func add(_ words: [String]) {
        for word in words where !candidates.contains(word) && !known.contains(word) {
            candidates.append(word)
            chosen.insert(word)
        }
    }

    private func ask() {
        isAsking = true
        problem = nil
        let prompt = Prompt(
            system: "あなたは、学校の授業に詳しい先生です。",
            user: "次は\(subject)の教科書の目次か、単元の名前です。この授業で先生が話しそうな専門用語を、1 行に 1 つずつ、30 個まで書いてください。説明や番号は書かないでください。\n\n\(text.prefix(1500))")
        Task {
            do {
                let output = try await model.processor.ask(prompt, limit: 400)
                add(output.components(separatedBy: .newlines).flatMap { Letters.runs(of: $0) }.filter { $0.count >= 2 && $0.count <= 20 })
            } catch {
                problem = error.localizedDescription
            }
            isAsking = false
        }
    }
}

/// 中学・高校の教科書によく出る用語を、科目ごとにまとめて入れる
private struct TermLists: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<String> = []

    var body: some View {
        NavigationStack {
            LookForm {
                Section {
                    ForEach(SchoolTerms.groups) { group in
                        Toggle(isOn: Binding(get: { chosen.contains(group.id) }, set: { if $0 { chosen.insert(group.id) } else { chosen.remove(group.id) } })) {
                            Text(group.name)
                            Text("\(group.words.count) 語。\(subject(of: group).isEmpty ? "全科目" : "「\(subject(of: group))」の授業")で使います。")
                        }
                    }
                } footer: {
                    Text("文字起こしと議事録の手がかりになります。入れた用語は、辞書の画面で消せます。").lookFoot()
                }
            }
            .navigationTitle("よく出る用語を入れる")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("入れる") {
                        for group in SchoolTerms.groups where chosen.contains(group.id) {
                            model.settings.glossary.add(group.words, subject: subject(of: group))
                        }
                        dismiss()
                    }
                    .disabled(chosen.isEmpty)
                }
            }
        }
    }

    /// 時間割にない科目の名前なら、全科目で使う
    private func subject(of group: SchoolTerms.Group) -> String {
        model.settings.subjects.contains(group.subject) ? group.subject : ""
    }
}

// MARK: 名前

private struct NamesEditor: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""

    var body: some View {
        let entries = model.library.names.entries.filter(\.active)
        LookForm {
            Section {
                ForEach(entries) { entry in
                    HStack {
                        Text(entry.text)
                        Spacer()
                        Text(entry.detected ? "自動 → ［名前\(entry.number)］" : "［名前\(entry.number)］").lookFaint()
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
                Text("端末の外に送る議事録では、ここの語を［名前1］のように置き換えます。「さん」や「先生」が付いた名前、メールアドレス、電話番号は自動で足します。").lookFoot()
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
        let name = engine == .groq ? $model.settings.groqModel : engine == .gemini ? $model.settings.geminiModel : $model.settings.openAIModel
        LookForm {
            Section {
                if hasKey {
                    HStack {
                        LookLabel("API キーを保存しています", icon: "key.fill")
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
                Text("文字起こしを、名前を伏せてから \(engine.label) に送ります。音声は送りません。\(cost)").lookFoot()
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
        switch engine {
        case .groq: URL(string: "https://console.groq.com/keys")
        case .gemini: URL(string: "https://aistudio.google.com/apikey")
        case .openAI, .local: URL(string: "https://platform.openai.com/api-keys")
        }
    }

    private var cost: String {
        switch engine {
        case .groq: "無料の枠で使えます。1分に送れる長さが決まっているので、長い授業は分けて送り、数分かかります。Groq の規約で、使えるのは18歳以上です。"
        case .gemini: "無料の枠で使えます。無料の枠では、送った文が Google のサービスの改善に使われることがあります。Google の規約で、使えるのは18歳以上です。"
        case .openAI, .local: "使った分の料金が OpenAI からかかります。"
        }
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
        LookForm {
            if model.isPaired { paired } else { pairing }
            if let failure { Text(failure).foregroundStyle(Paper.record) }
            ExternalServersSection()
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
            Text("server フォルダを Cloudflare に置いてからつなぎます。議事録と宿題、文字起こしは、名前を伏せてサーバーにも保存されます。録音は送りません。").lookFoot()
        }
    }

    @ViewBuilder private var paired: some View {
        if model.isServerOutdated {
            Section {
                LookLabel("サーバーが古いため、クラスに見せるページ、AI が文字起こしを読む機能、AI からのカードや時間割の直しが使えません。", icon: "exclamationmark.triangle")
                    .foregroundStyle(Paper.named("orange"))
            } footer: {
                Text("サーバーを新しくするには、リポジトリの server フォルダを、Cloudflare にもう一度公開します（server フォルダの README の「サーバーを新しくする」）。議事録はそのまま残ります。").lookFoot()
            }
        }
        Section {
            LabeledContent("AI に登録する URL") { Text(mcpURL).textSelection(.enabled) }
            IconButton("URL をコピー", icon: "doc.on.doc") { UIPasteboard.general.string = mcpURL }
        } footer: {
            Text("ChatGPT、Claude、Manus の「コネクタ」に、この URL を登録します。").lookFoot()
        }
        LookSection("同期") {
            if model.isSyncing {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("同期しています")
                }
            } else if let problem = model.syncProblem {
                Text(problem).foregroundStyle(Paper.record)
            } else if let date = model.lastSync {
                Text("最後の同期: \(date.formatted(date: .omitted, time: .standard))")
            }
            Button("今すぐ同期") { run { await model.sync() } }
        }
        Section {
            Toggle("文字起こしも AI に読ませる", isOn: Binding(get: { model.settings.sendsTranscripts }, set: { model.settings.sendsTranscripts = $0 }))
        } footer: {
            Text("名前を伏せた文字起こしをサーバーに送り、AI が授業の全文を読めるようにします。切ると、サーバーからも消します。").lookFoot()
        }
        SharedPages()
        LookSection("つながっている AI") {
            if grants.isEmpty { Text("ありません").lookFaint() }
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
            Text("サーバーの議事録は消えません。").lookFoot()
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

/// 作った「クラスに見せるページ」と、その取り消し
private struct SharedPages: View {
    @Environment(AppModel.self) private var model
    @State private var shares: [SyncClient.Share] = []

    var body: some View {
        LookSection("クラスに見せているページ") {
            if shares.isEmpty { Text("ありません").lookFaint() }
            ForEach(shares) { share in
                HStack {
                    VStack(alignment: .leading) {
                        Text(share.title)
                        Text("\(Date(timeIntervalSince1970: share.expiresAt / 1000).formatted(date: .abbreviated, time: .omitted)) まで")
                            .font(.look(.footnote)).lookFaint()
                    }
                    Spacer()
                    Button("やめる", role: .destructive) {
                        Task {
                            try? await model.client?.removeShare(share.id)
                            await load()
                        }
                    }
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let client = model.client, !model.isServerOutdated else { return shares = [] }
        shares = (try? await client.shares()) ?? []
    }
}
