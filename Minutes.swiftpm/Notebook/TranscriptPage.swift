import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

/// 文字起こしの画面。話題の見出し、自信がない言葉、直した所、もう 1 つの聞き方を出し、1 行ずつ直せる。
struct TranscriptView: View {
    let id: String
    @Environment(AppModel.self) private var model
    @State private var transcript: Transcript?
    /// 再生している発言
    @State private var current: UUID?
    /// 授業と関係ない会話も見せる
    @State private var showsAsides = false
    @State private var editing: Utterance?
    /// 話した人を直している発言
    @State private var naming: UUID?
    /// 辞書に覚えた語と、覚える前の辞書。取り消せるように残す。
    @State private var learned: (words: [String], before: Glossary)?
    @ScaledMetric private var timeWidth: CGFloat = 64
    /// 「先生」と「生徒1」で、文の始まりがずれないようにする
    @ScaledMetric private var nameWidth: CGFloat = 52

    var body: some View {
        let isHearing = model.processor.hearing == id
        // 文字にしている間は、できた所から順に出す
        let new: [Utterance] = isHearing ? model.processor.draft?.utterances ?? [] : []
        let all: [Utterance] = new.isEmpty ? transcript?.utterances ?? [] : new
        let utterances: [Utterance] = showsAsides ? all : all.filter { $0.aside != true }
        let asides = all.filter { $0.aside == true }.count
        let found = marks(in: utterances)
        let topics = new.isEmpty ? transcript?.topics ?? [] : []
        let heads = headings(topics, in: utterances)
        // 声で見分けた人。0 が先生。
        let voices = Set(utterances.compactMap(\.voice)).sorted()
        // 板書の写真は、撮った時刻の所に出す
        let photos = AttachmentText.place(model.attachments.items[id] ?? [], after: utterances)
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    header(isLive: !new.isEmpty, voices: voices, asides: asides, topics: topics, reader: reader)
                    ForEach(utterances) { utterance in
                        if let topic = heads[utterance.id] { heading(topic).id(topic) }
                        row(utterance, marks: found[utterance.id] ?? [], voices: voices)
                        if let shown = photos[utterance.id] { PhotoStrip(id: id, items: shown) }
                    }
                }
                .frame(maxWidth: 820).frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }
        }
        .overlay {
            if utterances.allSatisfy(\.text.isEmpty) {
                LookEmpty("文字起こしはまだありません", systemImage: "text.quote", description: Text(model.status(of: id) ?? ""))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { learnedBar }
        .background { PlaybackTracker(id: id, utterances: utterances, current: $current) }
        .task(id: isHearing ? nil : model.lessons.lessons[id]?.stage) { transcript = model.lessons.transcript(id) }
        .onChange(of: model.processor.activity == nil) { if model.processor.activity == nil { transcript = model.lessons.transcript(id) } }
        .sheet(item: $editing) { utterance in
            UtteranceEditor(id: id, utterance: utterance) { old, new in save(utterance, old: old, new: new) }
        }
    }

    private func heading(_ topic: Topic) -> some View {
        Text(topic.title).font(.title3.bold()).foregroundStyle(Paper.ink)
            .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: 上の行

    @ViewBuilder private func header(isLive: Bool, voices: [Int], asides: Int, topics: [Topic], reader: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if isLive {
                Text("文字にした所から出しています。").foregroundStyle(.secondary)
            } else if transcript?.complete == false {
                Text("録音中の途中結果です。").foregroundStyle(.secondary)
            }
            WrapLayout { tools(asides: asides, topics: topics, reader: reader) }
                .font(.subheadline)
            if !voices.isEmpty {
                let students = voices.filter { $0 > 0 }.count
                Text(students == 0 ? "声は、先生だけでした。" : "声で、先生と生徒\(students)人に分けました。違う時は、「先生」や「生徒」に触ると直せます。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 8)
    }

    @ViewBuilder private func tools(asides: Int, topics: [Topic], reader: ScrollViewProxy) -> some View {
        if topics.count > 1 {
            Menu("話題", systemImage: "list.bullet") {
                ForEach(topics, id: \.self) { topic in
                    Button("\(Clock.text(topic.start)) \(topic.title)") { withAnimation { reader.scrollTo(topic, anchor: .top) } }
                }
            }
            .buttonStyle(.look)
        }
        Toggle("「えー」なども出す", isOn: Binding(get: { !model.settings.omitsFillers }, set: { model.settings.omitsFillers = !$0 }))
            .toggleStyle(.button).buttonStyle(.look)
        if asides > 0 {
            Toggle("関係ない会話（\(asides)）", isOn: $showsAsides).toggleStyle(.button).buttonStyle(.look)
        }
        Menu("直す", systemImage: "wand.and.sparkles") {
            let engines = SummaryEngine.allCases.filter { model.canSummarize(with: $0) }
            Section("聞き間違いを AI に直させる") {
                ForEach(engines) { engine in
                    Button(engine.label) { model.processor.request(.fix(engine), for: id) }
                }
            }
            Button("iPadOS の文字起こしと比べる", systemImage: "rectangle.split.2x1") { model.processor.request(.compare, for: id) }
            Button("話している人を見分け直す", systemImage: "person.2.wave.2") { model.processor.request(.voices, for: id) }
                .disabled(model.lessons.audioURL(id) == nil)
        }
        .buttonStyle(.look)
        .disabled(transcript?.complete != true || model.processor.activity?.lessonID == id)
    }

    // MARK: 行

    private func row(_ utterance: Utterance, marks: [Mark.Kind], voices: [Int]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            // 1 行の発言でも押しやすいように、押せる所を上下に広げる。見た目の高さは変えない。
            TimeButton(time: utterance.start) { model.play(id, from: utterance.start) }.frame(width: timeWidth, alignment: .trailing)
            speakerButton(utterance, voices: voices)
            VStack(alignment: .leading, spacing: 6) {
                if !marks.isEmpty || utterance.original != nil {
                    HStack(spacing: 8) {
                        ForEach(marks, id: \.self) { MarkLabel(kind: $0) }
                        if utterance.original != nil { Label("直した", systemImage: "wand.and.sparkles").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                textButton(utterance)
                if let other = utterance.other {
                    Text("もう 1 つの聞き方: \(other)").font(.subheadline).foregroundStyle(Paper.named("orange"))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(utterance.id == current ? Paper.named("yellow").opacity(0.2) : Color.clear)
        .contextMenu { menu(utterance) }
    }

    private func speakerButton(_ utterance: Utterance, voices: [Int]) -> some View {
        let tint: Color = utterance.speaker == .teacher ? Paper.faint : Paper.named("green")
        let hint: String = voices.isEmpty ? "話した人を切り替えます" : "話した人を直します"
        let isNaming = Binding<Bool>(get: { naming == utterance.id }, set: { if !$0 { naming = nil } })
        return Button {
            if voices.isEmpty { change(utterance) { $0.speaker = utterance.speaker.other } } else { naming = utterance.id }
        } label: {
            Text(name(of: utterance, voices: voices)).padding(.vertical, 7).frame(minWidth: nameWidth, alignment: .leading).contentShape(.rect)
        }
        .padding(.vertical, -7)
        .tint(tint)
        .accessibilityHint(hint)
        .confirmationDialog("\(Clock.text(utterance.start)) に話した人", isPresented: isNaming, titleVisibility: .visible) { choices(utterance, voices: voices) }
    }

    private func textButton(_ utterance: Utterance) -> some View {
        let ink: Color = utterance.aside == true ? Color.secondary : Paper.ink
        return Button { editing = utterance } label: {
            Text(styled(utterance)).foregroundStyle(ink).multilineTextAlignment(.leading).padding(.vertical, 7).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, -7)
        .accessibilityHint("直します")
    }

    @ViewBuilder private func menu(_ utterance: Utterance) -> some View {
        Button("直す", systemImage: "pencil") { editing = utterance }
        if let original = utterance.original {
            Button("元の文に戻す", systemImage: "arrow.uturn.backward") {
                change(utterance) {
                    $0.text = original
                    $0.original = nil
                }
            }
        }
        if utterance.aside == true {
            Button("授業の会話に戻す", systemImage: "eye") { change(utterance) { $0.aside = nil } }
        } else {
            Button("授業と関係ない会話にする", systemImage: "eye.slash") { change(utterance) { $0.aside = true } }
        }
    }

    private func name(of utterance: Utterance, voices: [Int]) -> String {
        guard utterance.speaker == .student, let voice = utterance.voice else { return utterance.speaker.label }
        return name(voice, voices)
    }

    /// 生徒が 1 人なら、番号は付けない
    private func name(_ voice: Int, _ voices: [Int]) -> String {
        voice == 0 ? Speaker.teacher.label : voices.filter { $0 > 0 }.count > 1 ? "生徒\(voice)" : Speaker.student.label
    }

    /// この発言だけを直すか、同じ声の発言をまとめて直す
    @ViewBuilder private func choices(_ utterance: Utterance, voices: [Int]) -> some View {
        let students = voices.filter { $0 > 0 }
        if utterance.speaker == .teacher {
            ForEach(students.prefix(6), id: \.self) { voice in
                Button("この発言は、\(name(voice, voices))") { change(utterance) { $0.give(to: voice) } }
            }
            Button("この発言は、ほかの生徒") { change(utterance) { $0.give(to: nil) } }
        } else {
            Button("この発言は、先生") { change(utterance) { $0.give(to: 0) } }
        }
        if let voice = utterance.voice, voice > 0 {
            Button("\(name(voice, voices))の発言は、全部先生") { changeVoice { $0.give(voice, to: 0) } voices: { $0.give(voice, to: 0) } }
            Button("先生と\(name(voice, voices))が逆") { changeVoice { $0.swap(voice, 0) } voices: { $0.swap(voice, 0) } }
            ForEach(students.filter { $0 != voice }.prefix(6), id: \.self) { other in
                Button("\(name(voice, voices))は、\(name(other, voices))と同じ人") { changeVoice { $0.give(voice, to: other) } voices: { $0.give(voice, to: other) } }
            }
        }
    }

    /// 自信がない言葉に下線を引き、もう 1 つの聞き方と違う所に色を付ける
    private func styled(_ utterance: Utterance) -> AttributedString {
        let text = model.settings.omitsFillers ? utterance.text : utterance.full ?? utterance.text
        var result = AttributedString(text)
        for word in utterance.doubts ?? [] where !word.isEmpty {
            var rest = result.startIndex..<result.endIndex
            while let found = result[rest].range(of: word) {
                result[found].underlineStyle = .single
                result[found].foregroundColor = .orange
                rest = found.upperBound..<result.endIndex
            }
        }
        if let other = utterance.other {
            let characters = result.characters
            for change in TextDiff.changes(from: text, to: other) where !change.place.isEmpty {
                let start = characters.index(characters.startIndex, offsetBy: change.place.lowerBound)
                let end = characters.index(characters.startIndex, offsetBy: change.place.upperBound)
                result[start..<end].backgroundColor = Paper.named("orange").opacity(0.25)
            }
        }
        return result
    }

    /// 話題の見出しを出す発言
    private func headings(_ topics: [Topic], in utterances: [Utterance]) -> [UUID: Topic] {
        guard topics.count > 1 else { return [:] }
        var found: [UUID: Topic] = [:]
        for topic in topics {
            if let first = utterances.first(where: { $0.start >= topic.start - 0.5 }), found[first.id] == nil { found[first.id] = topic }
        }
        return found
    }

    /// 録音中に付けた印を、その時の発言に付ける
    private func marks(in utterances: [Utterance]) -> [UUID: [Mark.Kind]] {
        var found: [UUID: [Mark.Kind]] = [:]
        for mark in model.lessons.lessons[id]?.marks ?? [] {
            guard let utterance = utterances.last(where: { $0.start <= mark.time }) ?? utterances.first else { continue }
            if found[utterance.id]?.contains(mark.kind) != true { found[utterance.id, default: []].append(mark.kind) }
        }
        return found
    }

    // MARK: 直す

    private func change(_ utterance: Utterance, _ edit: (inout Utterance) -> Void) {
        guard var changed = transcript, let index = changed.utterances.firstIndex(where: { $0.id == utterance.id }) else { return }
        edit(&changed.utterances[index])
        transcript = changed
        model.attempt { try model.lessons.save(changed, for: id) }
    }

    /// 同じ声の発言をまとめて直し、覚えた先生の声も直す
    private func changeVoice(_ edit: (inout Transcript) -> Void, voices adjust: (inout LessonVoices) -> Void) {
        guard var changed = transcript, let lesson = model.lessons.lessons[id] else { return }
        var people = model.lessons.voices(id) ?? LessonVoices()
        edit(&changed)
        adjust(&people)
        transcript = changed
        let lines = changed, voices = people
        model.attempt {
            try model.lessons.save(lines, for: id)
            try model.lessons.save(voices, for: id)
            try model.teachers.change { $0.learn(lesson, lines, voices, timetable: model.settings.timetable) }
        }
    }

    /// 直した文を保存し、正しい語を辞書に覚える
    private func save(_ utterance: Utterance, old: String, new: String) {
        guard new != old else { return }
        change(utterance) { line in
            line.text = new
            line.full = nil
            line.doubts = nil
            line.other = nil
        }
        let subject = model.lessons.lessons[id]?.subject ?? ""
        let before = model.settings.glossary
        var glossary = before
        let words = glossary.learn(from: old, to: new, subject: subject)
        guard !words.isEmpty else { return }
        model.settings.glossary = glossary
        learned = (words, before)
    }

    @ViewBuilder private var learnedBar: some View {
        if let learned {
            HStack(spacing: 12) {
                Label("辞書に覚えました: \(learned.words.joined(separator: "、"))", systemImage: "character.book.closed")
                Spacer(minLength: 0)
                Button("取り消す") {
                    model.settings.glossary = learned.before
                    self.learned = nil
                }
                .buttonStyle(.look)
                Button("閉じる") { self.learned = nil }.buttonStyle(.look)
            }
            .font(.subheadline)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(.bar)
        }
    }
}

/// 1 つの発言を直す。その所の声を聞きながら直せる。
private struct UtteranceEditor: View {
    let id: String
    let utterance: Utterance
    var onSave: (String, String) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            LookForm {
                Section {
                    TextField("文", text: $text, axis: .vertical).lineLimit(3...10)
                    Button("この所を聞く", systemImage: "play.circle") { model.play(id, from: max(utterance.start - 1, 0)) }
                }
                if let doubts = utterance.doubts, !doubts.isEmpty {
                    Section("聞き取りに自信がない言葉") { Text(doubts.joined(separator: "、")).foregroundStyle(Paper.named("orange")) }
                }
                if let other = utterance.other {
                    Section("もう 1 つの聞き方") {
                        Text(other)
                        Button("こちらにする") { text = other }
                    }
                }
                if let original = utterance.original {
                    Section("直す前の文") {
                        Text(original)
                        Button("元に戻す") { text = original }
                    }
                }
                Section {
                    EmptyView()
                } footer: {
                    Text("直した専門用語は、辞書に覚えて、次から同じ間違いを直します。")
                }
            }
            .navigationTitle("\(Clock.text(utterance.start)) の発言を直す")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(utterance.text, text.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .saves()
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { text = utterance.text }
        }
    }
}

/// 録音中に付けた印
struct MarkLabel: View {
    var kind: Mark.Kind

    var body: some View {
        Label(kind.label, systemImage: kind.icon)
            .font(.caption.bold()).foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(kind.color, in: .capsule)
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
