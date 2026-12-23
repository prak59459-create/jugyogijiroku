import SwiftUI

struct MinutesDetailView: View {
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

    var body: some View {
        let minutes = model.library.minutes[id]
        let lesson = model.lessons.lessons[id]
        let page = chosenPage ?? (model.processor.hearing == id ? .transcript : .minutes)
        Group {
            switch page {
            case .minutes: MinutesPage(id: id, minutes: minutes)
            case .transcript: TranscriptView(id: id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paper.page)
        .safeAreaInset(edge: .top, spacing: 0) { status }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.lessons.audioURL(id) != nil { PlayerBar(id: id) }
        }
        .navigationTitle(minutes?.title ?? lesson?.subject ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("表示", selection: Binding(get: { page }, set: { chosenPage = $0 })) {
                    ForEach(Page.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if let minutes { Button("直す", systemImage: "pencil") { editing = minutes } }
                Menu("その他", systemImage: "ellipsis.circle") { menu(lesson) }
            }
        }
        .sheet(item: $editing) { MinutesEditor(item: $0) }
        .confirmationDialog("議事録と録音を消しますか？", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("消す", role: .destructive) { model.delete(id) }
        } message: {
            Text("元に戻せません。")
        }
        .confirmationDialog("音声だけを消しますか？", isPresented: $confirmsAudioDelete, titleVisibility: .visible) {
            Button("音声を消す", role: .destructive) {
                if model.player.lessonID == id { model.player.unload() }
                model.attempt { try model.lessons.deleteAudio(id) }
            }
        } message: {
            Text("議事録と文字起こしは残ります。音声は元に戻せません。")
        }
    }

    /// 処理中か失敗した時だけ出す
    @ViewBuilder private var status: some View {
        if let activity = model.processor.activity, activity.lessonID == id {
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
        if lesson != nil {
            WriteMenu(id: id, title: model.library.minutes[id] == nil ? "議事録を作る" : "議事録を作り直す")
            if model.lessons.audioURL(id) != nil {
                Button("文字起こしをやり直す", systemImage: "waveform") { model.processor.request(.transcribe, for: id) }
                Button("音声だけを消す", systemImage: "speaker.slash", role: .destructive) { confirmsAudioDelete = true }
            }
        }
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
        .disabled((model.lessons.lessons[id]?.stage).map { $0 == .recording || $0 == .recorded } ?? true)
    }
}

/// 書いている間は書きかけを、それ以外の時はできた議事録を出す
private struct MinutesPage: View {
    let id: String
    var minutes: Minutes?
    @Environment(AppModel.self) private var model

    var body: some View {
        if let draft = model.processor.draft, draft.lessonID == id, !(draft.thinking.isEmpty && draft.minutes.isEmpty) {
            DraftView(draft: draft)
        } else if let minutes {
            NotebookView(minutes: minutes)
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
                Image(systemName: isLoaded && player.isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 36, height: 36)
            }
            .accessibilityLabel(isLoaded && player.isPlaying ? "止める" : "再生")
            Text(Clock.text(isLoaded ? player.time : 0)).monospacedDigit()
            Slider(
                value: Binding(get: { isLoaded ? player.time : 0 }, set: { isLoaded ? player.seek(to: $0) : model.play(id, from: $0) }),
                in: 0...max(duration, 1))
                .accessibilityLabel("再生位置")
            Text(Clock.text(duration)).monospacedDigit()
            Menu("\(player.rate.formatted())倍") {
                ForEach([Float(1), 1.25, 1.5, 2], id: \.self) { rate in
                    Button("\(rate.formatted())倍") { player.rate = rate }
                }
            }
        }
        .disabled(model.recorder.isActive)
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(.bar)
    }
}

// MARK: 文字起こし

private struct TranscriptView: View {
    let id: String
    @Environment(AppModel.self) private var model
    @State private var transcript: Transcript?
    /// 再生している発言
    @State private var current: UUID?
    @ScaledMetric private var timeWidth: CGFloat = 64

    var body: some View {
        let isHearing = model.processor.hearing == id
        // 文字にしている間は、できた所から順に出す
        let new = isHearing ? model.processor.draft?.utterances ?? [] : []
        let utterances = new.isEmpty ? transcript?.utterances ?? [] : new
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !new.isEmpty {
                    Text("文字にした所から出しています。").foregroundStyle(.secondary).padding(12)
                } else if transcript?.complete == false {
                    Text("録音中の途中結果です。").foregroundStyle(.secondary).padding(12)
                }
                ForEach(utterances) { row($0) }
            }
            .frame(maxWidth: 820).frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
        .overlay {
            if utterances.allSatisfy(\.text.isEmpty) {
                ContentUnavailableView("文字起こしはまだありません", systemImage: "text.quote", description: Text(model.status(of: id) ?? ""))
            }
        }
        .background { PlaybackTracker(id: id, utterances: utterances, current: $current) }
        .task(id: isHearing ? nil : model.lessons.lessons[id]?.stage) { transcript = model.lessons.transcript(id) }
    }

    private func row(_ utterance: Utterance) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Button(Clock.text(utterance.start)) { model.play(id, from: utterance.start) }.monospacedDigit().frame(width: timeWidth, alignment: .trailing)
                .accessibilityLabel("\(Clock.text(utterance.start)) から再生")
            Button(utterance.speaker.label) { toggleSpeaker(utterance) }
                .tint(utterance.speaker == .teacher ? Color.secondary : .green)
                .accessibilityHint("話した人を切り替えます")
            Text(model.settings.omitsFillers ? utterance.text : utterance.full ?? utterance.text)
                .foregroundStyle(Paper.ink).textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(utterance.id == current ? Color.yellow.opacity(0.2) : .clear)
    }

    private func toggleSpeaker(_ utterance: Utterance) {
        guard var changed = transcript, let index = changed.utterances.firstIndex(where: { $0.id == utterance.id }) else { return }
        changed.utterances[index].speaker = utterance.speaker.other
        transcript = changed
        model.attempt { try model.lessons.save(changed, for: id) }
    }
}

/// 再生位置が変わるたびに一覧全体を描き直さないよう、ここだけで追いかける
private struct PlaybackTracker: View {
    let id: String
    var utterances: [Utterance]
    @Binding var current: UUID?
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        Color.clear.onChange(of: player.time) { _, time in
            current = player.lessonID == id ? utterances.last { $0.start <= time }?.id : nil
        }
    }
}

// MARK: 編集

private struct MinutesEditor: View {
    @State var item: Minutes
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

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
                Section("本文（Markdown）") {
                    TextEditor(text: $item.body).font(.body.monospaced()).frame(minHeight: 420)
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
                }
            }
        }
        .interactiveDismissDisabled(item != model.library.minutes[item.id])
    }
}
