import MinutesCore
import MinutesEngine
import MinutesModel
import SwiftUI
import UniformTypeIdentifiers

/// 鍵がかかっていれば、開けるまで中身を見せない
public struct MinutesDetailView: View {
    public let id: String

    public init(id: String) {
        self.id = id
    }
    @Environment(AppModel.self) private var model

    public var body: some View {
        if model.isShut(id) { LockedLesson(id: id) } else { MinutesDetail(id: id) }
    }
}

private struct MinutesDetail: View {
    enum Page: String, CaseIterable {
        case minutes = "議事録"
        case transcript = "文字起こし"
    }

    let id: String
    @Environment(AppModel.self) private var model
    /// 選ぶまでは、文字起こしの間だけ文字起こしを、ほかの時は議事録を出す
    @State private var chosenPage: Page?
    @State private var editing: Minutes?
    @State private var confirmsDelete = false
    @State private var confirmsAudioDelete = false
    @State private var isTrimming = false
    @State private var isJoining = false
    @State private var isComparing = false
    @State private var isAsking = false
    @State private var editsExtra = false
    /// 大事な言葉を隠して覚える
    @State private var hidesTerms = false
    /// 議事録の上に手書きする
    @State private var isInking = false
    @State private var isSharing = false
    @State private var usesTools = false
    @State private var isSideBySide = false
    @AppStorage("fingerDraws") private var fingerDraws = false

    var body: some View {
        let minutes: Minutes? = model.library.minutes[id]
        let lesson: Lesson? = model.lessons.lessons[id]
        let page: Page = chosenPage ?? (model.processor.hearing == id ? .transcript : .minutes)
        let title: String = minutes?.title ?? lesson?.subject ?? ""
        Group {
            switch page {
            case .minutes: MinutesPage(id: id, minutes: minutes, hidesTerms: hidesTerms, isInking: isInking, fingerDraws: fingerDraws)
            case .transcript: TranscriptView(id: id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paper.page)
        .safeAreaInset(edge: .top, spacing: 0) { status }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.lessons.audioURL(id) != nil { PlayerBar(id: id) }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { pagePicker(page) }
            ToolbarItemGroup(placement: .primaryAction) {
                favoriteButton
                if minutes != nil, page == .minutes { inkMenu }
                if let minutes {
                    Button("直す", systemImage: "pencil") { editing = minutes }
                    Menu("覚える", systemImage: "graduationcap") { studyMenu(minutes, hasLesson: lesson != nil) }
                }
                Button("渡す・印刷する", systemImage: "square.and.arrow.up") { isSharing = true }
                Menu("その他", systemImage: "ellipsis.circle") { menu(lesson) }
            }
        }
        .sheet(item: $editing) { MinutesEditor(item: $0) }
        .sheet(isPresented: $isTrimming) { TrimView(id: id) }
        .sheet(isPresented: $isComparing) { CompareMinutes(id: id) }
        .sheet(isPresented: $isAsking) { AskSheet(id: id) }
        .sheet(isPresented: $editsExtra) { ExtraEditor(id: id) }
        .sheet(isPresented: $isSharing) { ShareSheet(id: id) }
        .sheet(isPresented: $usesTools) { ToolRunner(id: id) }
        .fullScreenCover(isPresented: $isSideBySide) { SideBySideView(id: id) }
        .fileImporter(isPresented: $isJoining, allowedContentTypes: [.audio, .movie]) { result in
            model.attempt { try model.join(result.get(), to: id) }
        }
        .confirmationDialog("議事録と録音を消しますか？", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("消す", role: .destructive) { model.delete(id) }
        } message: {
            Text("元に戻せません。")
        }
        .confirmationDialog("音声だけを消しますか？", isPresented: $confirmsAudioDelete, titleVisibility: .visible) {
            Button("音声を消す", role: .destructive) { deleteAudio() }
        } message: {
            Text("議事録と文字起こしは残ります。音声は元に戻せません。")
        }
    }

    private func pagePicker(_ page: Page) -> some View {
        Picker("表示", selection: Binding(get: { page }, set: { chosenPage = $0 })) {
            ForEach(Page.allCases, id: \.self) { Text($0.rawValue) }
        }
        .pickerStyle(.segmented)
    }

    private var favoriteButton: some View {
        let isFavorite = model.extras[id].favorite
        let title: String = isFavorite ? "お気に入りから外す" : "お気に入りにする"
        let symbol: String = isFavorite ? "star.fill" : "star"
        return Button(title, systemImage: symbol) {
            model.attempt { try model.extras.change(id) { $0.favorite.toggle() } }
        }
    }

    private var inkMenu: some View {
        let symbol: String = isInking ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle"
        let action: String = isInking ? "手書きを終える" : "手書きする"
        return Menu {
            Toggle("議事録に手書きする", systemImage: "pencil.tip", isOn: $isInking)
            Toggle("指でも書く", systemImage: "hand.draw", isOn: $fingerDraws)
        } label: {
            Label("手書き", systemImage: symbol)
        } primaryAction: {
            isInking.toggle()
        }
        .accessibilityLabel(action)
    }

    @ViewBuilder private func studyMenu(_ minutes: Minutes, hasLesson: Bool) -> some View {
        Toggle("大事な言葉を隠す", systemImage: "eye.slash", isOn: $hidesTerms)
        Button("この授業に質問する", systemImage: "questionmark.bubble") { isAsking = true }
        Button("AI にカードを作らせる", systemImage: "rectangle.stack.badge.plus") { makeCards(minutes) }
        if hasLesson, model.lessons.audioURL(id) != nil {
            Button("大事な所だけ聞く", systemImage: "star.circle") { model.playHighlights(id) }
        }
        if model.narrator.reading == id {
            Button("読み上げを止める", systemImage: "stop.circle") { model.narrator.stop() }
        } else {
            Button("議事録を読み上げる", systemImage: "speaker.wave.2") {
                model.player.pause()
                model.narrator.read(minutes)
            }
        }
        Picker("読み上げの速さ", selection: Binding(get: { model.narrator.rate }, set: { model.narrator.rate = $0 })) {
            Text("ゆっくり").tag(Float(0.4))
            Text("ふつう").tag(Float(0.5))
            Text("速い").tag(Float(0.58))
        }
    }

    private func deleteAudio() {
        if model.player.lessonID == id { model.player.unload() }
        model.attempt { try model.lessons.deleteAudio(id) }
    }

    /// AI に一問一答を作らせて、復習のカードに足す
    private func makeCards(_ minutes: Minutes) {
        Task {
            do {
                let output = try await model.processor.ask(CardMaker.prompt(for: minutes), limit: 900)
                let count = try model.study.add(CardMaker.cards(fromAnswer: output, minutes: minutes))
                model.trouble = Trouble(count > 0 ? "カードを\(count)枚足しました。「勉強」で復習できます。" : "新しいカードはありませんでした。")
            } catch {
                model.report(error)
            }
        }
    }

    /// 処理中か失敗した時だけ出す
    @ViewBuilder private var status: some View {
        if let label = model.editor.working[id] {
            HStack(spacing: 10) {
                ProgressView()
                Text(label)
            }
            .font(.subheadline).padding(12).frame(maxWidth: .infinity).background(.bar)
        } else if let activity = model.processor.activity, activity.lessonID == id {
            ActivityLabel(activity: activity).padding(12).frame(maxWidth: .infinity).background(.bar)
        } else if model.library.minutes[id] != nil, let failure = model.lessons.lessons[id]?.failure {
            HStack(spacing: 12) {
                Label(failure, systemImage: "exclamationmark.triangle")
                FailureButtons(id: id)
            }
            .font(.subheadline).padding(12).frame(maxWidth: .infinity).background(.bar)
        }
    }

    @ViewBuilder private func menu(_ lesson: Lesson?) -> some View {
        if let lesson {
            WriteMenu(id: id, title: model.library.minutes[id] == nil ? "議事録を作る" : "議事録を作り直す")
            Button("単元とタグ", systemImage: "tag") { editsExtra = true }
            Button("ほかの授業と並べて見る", systemImage: "rectangle.split.2x1") { isSideBySide = true }
            Button("ほかの MCP の道具を使う", systemImage: "wrench.and.screwdriver") { usesTools = true }
            Menu("この授業の議事録の長さ", systemImage: "text.alignleft") {
                Picker("長さ", selection: Binding(get: { lesson.length }, set: { length in model.attempt { try model.lessons.update(id) { $0.length = length } } })) {
                    Text("設定のとおり（\(model.settings.minutesLength.label)）").tag(MinutesLength?.none)
                    ForEach(MinutesLength.allCases) { Text($0.label).tag(MinutesLength?.some($0)) }
                }
            }
            if model.library.minutes[id] != nil {
                Menu("もう 1 つ書かせて比べる", systemImage: "square.split.2x1") {
                    ForEach(SummaryEngine.allCases.filter { model.canSummarize(with: $0) }) { engine in
                        Button(engine.label) { model.processor.request(.alternative(engine), for: id) }
                    }
                }
                .disabled(lesson.stage != .summarized)
                if model.lessons.alternative(id) != nil { Button("書き比べを見る", systemImage: "rectangle.split.2x1") { isComparing = true } }
            }
            if model.lessons.audioURL(id) != nil {
                Button("文字起こしをやり直す", systemImage: "waveform") { model.processor.request(.transcribe, for: id) }
                Group {
                    Button("始めと終わりを切り取る", systemImage: "scissors") { isTrimming = true }
                    Button("ほかの録音と合わせる", systemImage: "arrow.trianglehead.merge") { isJoining = true }
                    Button("音声だけを消す", systemImage: "speaker.slash", role: .destructive) { confirmsAudioDelete = true }
                }
                .disabled(model.editor.working[id] != nil)
            }
        }
        let isLocked = model.extras[id].locked == true
        Button(isLocked ? "鍵を外す" : "この授業に鍵をかける", systemImage: isLocked ? "lock.open" : "lock") { model.setLocked(id, !isLocked) }
        Button("消す", systemImage: "trash", role: .destructive) { confirmsDelete = true }
    }
}

/// どの AI で作るかを選ぶ
struct WriteMenu: View {
    let id: String
    var title: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let engines = SummaryEngine.allCases.filter { model.canSummarize(with: $0) }
        Menu(title, systemImage: "sparkles") {
            ForEach(engines) { engine in
                Button(engine.label) { model.processor.request(.summarize(engine), for: id) }
            }
            if engines.isEmpty { Button("使う AI を設定する") { model.screen = .settings } }
        }
        .disabled(isTooEarly)
    }

    /// 文字起こしが、まだできていない
    private var isTooEarly: Bool {
        guard let stage = model.lessons.lessons[id]?.stage else { return true }
        return stage == .recording || stage == .recorded
    }
}

/// 書いている間は書きかけを、それ以外の時はできた議事録を出す
private struct MinutesPage: View {
    let id: String
    var minutes: Minutes?
    var hidesTerms = false
    var isInking = false
    var fingerDraws = false
    @Environment(AppModel.self) private var model

    var body: some View {
        if let draft = model.processor.draft, draft.lessonID == id, !(draft.thinking.isEmpty && draft.minutes.isEmpty) {
            DraftView(draft: draft)
        } else if let minutes {
            NotebookView(minutes: minutes, hidesTerms: hidesTerms, isInking: isInking, fingerDraws: fingerDraws)
        } else {
            Unwritten(id: id)
        }
    }
}

/// 議事録がまだない授業
private struct Unwritten: View {
    let id: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let lesson = model.lessons.lessons[id]
        ContentUnavailableView {
            Label("議事録はまだありません", systemImage: "waveform")
        } description: {
            Text(model.status(of: id) ?? "")
        } actions: {
            if lesson?.failure != nil {
                HStack(spacing: 12) { FailureButtons(id: id) }
            } else if lesson?.stage == .recorded {
                Button("文字起こしをする") { model.processor.request(.transcribe, for: id) }.buttonStyle(.borderedProminent)
            } else {
                WriteMenu(id: id, title: "議事録を作る").menuStyle(.button).buttonStyle(.borderedProminent)
            }
        }
    }
}

struct PlayerBar: View {
    let id: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        let isLoaded = player.lessonID == id
        let duration = isLoaded ? player.duration : model.lessons.lessons[id]?.duration ?? 0
        HStack(spacing: 14) {
            Button {
                if isLoaded, player.isPlaying { player.pause() } else { model.play(id) }
            } label: {
                Image(systemName: isLoaded && player.isPlaying ? "pause.fill" : "play.fill").font(.title2).padding(8).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .accessibilityLabel(isLoaded && player.isPlaying ? "止める" : "再生")
            Text(Clock.text(isLoaded ? player.time : 0)).monospacedDigit()
            Slider(
                value: Binding(get: { isLoaded ? player.time : 0 }, set: { isLoaded ? player.seek(to: $0) : model.play(id, from: $0) }),
                in: 0...max(duration, 1))
                .accessibilityLabel("再生位置")
            Text(Clock.text(duration)).monospacedDigit()
            Toggle(isOn: Binding(get: { player.isClear }, set: { player.isClear = $0 })) {
                Label("声を聞きやすくする", systemImage: "person.wave.2").labelStyle(.iconOnly).frame(minWidth: 36, minHeight: 36)
            }
            .toggleStyle(.button)
            .accessibilityHint("雑音を弱め、小さい声を大きくします")
            Menu("\(player.rate.formatted())倍") {
                ForEach([Float(1), 1.25, 1.5, 2], id: \.self) { rate in
                    Button("\(rate.formatted())倍") { player.rate = rate }
                }
            }
        }
        .disabled(model.recorder.isActive || model.editor.working[id] != nil)
        .padding(.horizontal, 20).padding(.vertical, 4)
        .background(.bar)
    }
}

// MARK: 編集

private struct MinutesEditor: View {
    @State var item: Minutes
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var makesTable = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("題名", text: $item.title)
                SubjectPicker(subject: $item.subject)
                DatePicker("日付", selection: Binding(get: { item.date.date }, set: { item.date = Day($0) }), displayedComponents: .date)
                Picker("時限", selection: $item.period) {
                    Text(periodLabel(nil)).tag(Int?.none)
                    ForEach(1...max(model.settings.timetable.periods.count, item.period ?? 1), id: \.self) { Text(periodLabel($0)).tag(Int?.some($0)) }
                }
                Section {
                    TextEditor(text: $item.body).font(.body.monospaced()).frame(minHeight: 420)
                } header: {
                    HStack {
                        Text("本文（Markdown）")
                        Spacer()
                        Button("表を入れる", systemImage: "tablecells") { makesTable = true }.textCase(nil)
                    }
                }
            }
            .sheet(isPresented: $makesTable) {
                TableMaker { table in
                    let end = item.body.hasSuffix("\n") ? "" : "\n"
                    item.body += end + "\n" + table + "\n"
                }
            }
            .navigationTitle("議事録を直す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        model.attempt {
                            try model.library.save(item)
                            try model.lessons.update(item.id) {
                                $0.subject = item.subject
                                $0.date = item.date
                                $0.period = item.period
                            }
                        }
                        dismiss()
                    }
                    .saves()
                }
            }
        }
        .interactiveDismissDisabled(item != model.library.minutes[item.id])
    }
}
