import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

/// 議事録をノートのように表示する。左の余白に録音の時刻、右に本文。
struct NotebookView: View {
    var minutes: Minutes
    /// 大事な言葉を隠して覚える（赤いシートの代わり）
    var hidesTerms = false
    /// 議事録の上に手書きする
    var isInking = false
    var fingerDraws = false
    @Environment(AppModel.self) private var model
    @State private var aiLines: Set<String>?
    @State private var thinking: String?
    @State private var transcript: Transcript?
    /// 文字起こしと見比べて分かったこと。長い授業では時間がかかるので、裏で調べておく。
    @State private var facts = LessonFacts()
    /// AI が MCP で直す前の本文
    @State private var revision: AIRevision?
    /// 書き直させている見出し
    @State private var rewriting: String?
    /// 元の発言を見ている行
    @State private var tracing: String?
    /// 言いかえさせている行と、やさしくするか
    @State private var explaining: (line: String, easier: Bool)?
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    /// 左の余白の幅。文字を大きくすると、時刻が入るように広がる。
    static let marginWidth: CGFloat = 76

    var body: some View {
        let sections = MinutesText.sections(of: minutes.body).filter { $0.heading != SubjectTemplate.memo }
        let context = self.context
        let hasInk = isInking || model.attachments.drawing(for: minutes.id) != nil
        ScrollView {
            NotebookPage {
                header
                if let revision {
                    AIRevisionBanner(revision: revision) { undo in
                        model.attempt { try undo ? model.library.undoAIRevision(minutes.id) : model.library.keepAIRevision(minutes.id) }
                        self.revision = nil
                    }
                    .padding(.leading, margin + 16).padding(.trailing, 24).padding(.bottom, 12)
                }
                if !facts.emphasis.isEmpty { EmphasisList(id: minutes.id, items: facts.emphasis).padding(.leading, margin + 16).padding(.trailing, 24) }
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    SectionView(section: section, context: context)
                }
                AttachmentsSection(id: minutes.id)
                MemoEditor(minutes: minutes)
                RelatedList(minutes: minutes).padding(.leading, margin + 16).padding(.trailing, 24).padding(.bottom, 24)
                if let thinking {
                    DisclosureGroup("AI が考えたこと") { ThinkingText(text: thinking).padding(.top, 10) }
                        .tint(Paper.faint)
                        .padding(.leading, margin + 16).padding(.trailing, 24).padding(.bottom, 40)
                }
            }
            // 手書きは、ページの上に重ねる。書いている時だけ触れる。
            .overlay {
                if hasInk {
                    InkLayer(id: minutes.id, isEditing: isInking, fingerDraws: fingerDraws).id(minutes.id).allowsHitTesting(isInking)
                }
            }
        }
        .foregroundStyle(Paper.ink)
        .dynamicTypeSize(model.settings.noteSize.range)
        .task(id: minutes) {
            aiLines = model.library.aiLines(minutes.id)
            thinking = model.lessons.thinking(minutes.id)
            let lines = model.lessons.transcript(minutes.id)
            transcript = lines
            revision = model.library.aiRevision(minutes.id)
            var found = LessonFacts()
            if let lines {
                let body = minutes.body, marks = model.lessons.lessons[minutes.id]?.marks ?? []
                found = await Task.detached(priority: .userInitiated) { LessonFacts(body: body, transcript: lines, marks: marks) }.value
            }
            if !Task.isCancelled { facts = found }
        }
        .sheet(item: named($rewriting)) { heading in RewriteSheet(id: minutes.id, heading: heading.name) }
        .sheet(item: named($tracing)) { line in SourcesSheet(id: minutes.id, line: line.name, utterances: transcript?.utterances ?? []) }
        .sheet(item: explained) { item in
            ExplainSheet(line: String(item.name.dropFirst()), subject: minutes.subject, easier: item.name.hasPrefix("1"))
        }
    }

    private var context: NotebookContext {
        let hidden: Set<String> = hidesTerms ? Set(model.study.data.cards.values.filter { $0.minutesId == minutes.id }.map(\.front)) : []
        var marks: [String: LineMark.Color] = [:]
        for mark in model.extras[minutes.id].marks ?? [] { marks[mark.line] = mark.color }
        return NotebookContext(
            id: minutes.id, isMath: minutes.subject.contains("数学"), aiLines: aiLines, isRecorded: transcript != nil, doubtful: facts.doubtful,
            hidden: hidden, marks: marks, changed: revision?.changed ?? [],
            rewrite: { rewriting = $0 }, trace: { tracing = $0 }, explain: { explaining = ($0, $1) },
            mark: { line, color in mark(line, color) })
    }

    private func named(_ text: Binding<String?>) -> Binding<Named?> {
        Binding(get: { text.wrappedValue.map { Named(name: $0) } }, set: { text.wrappedValue = $0?.name })
    }

    private var explained: Binding<Named?> {
        Binding(get: { explaining.map { Named(name: ($0.easier ? "1" : "0") + $0.line) } }, set: { if $0 == nil { explaining = nil } })
    }

    /// 線を引く。同じ行の線は 1 つだけ。
    private func mark(_ line: String, _ color: LineMark.Color?) {
        let key = MinutesText.lineKey(line)
        model.attempt {
            try model.extras.change(minutes.id) { extra in
                var list = (extra.marks ?? []).filter { $0.line != key }
                if let color { list.append(LineMark(line: key, color: color)) }
                extra.marks = list.isEmpty ? nil : list
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            WrapLayout(spacing: 14, lineSpacing: 4) {
                Text("\(String(minutes.date.year))年\(minutes.date.label)")
                Text(periodLabel(minutes.period))
                SubjectLabel(subject: minutes.subject)
            }
            .lookFaint()
            LookTitle(minutes.title, .page)
        }
        .padding(.leading, margin + 16).padding(.trailing, 24)
        .padding(.top, 28).padding(.bottom, 12)
    }
}

/// シートに渡すための名前
struct Named: Identifiable {
    var name: String
    var id: String { name }
}

/// 行の表示に使う、議事録全体のこと
struct NotebookContext {
    var id: String
    /// 数式を教科書のように出す
    var isMath = false
    var aiLines: Set<String>?
    /// 元の発言がある。書いている途中は false。
    var isRecorded = false
    /// 授業の中に見つからない行（MinutesText.lineKey）
    var doubtful: Set<String> = []
    /// 隠して覚える言葉
    var hidden: Set<String> = []
    /// 線を引いた行（MinutesText.lineKey）と色
    var marks: [String: LineMark.Color] = [:]
    /// AI が MCP で直した行
    var changed: Set<String> = []
    var rewrite: (String) -> Void = { _ in }
    var trace: (String) -> Void = { _ in }
    var explain: (String, Bool) -> Void = { _, _ in }
    var mark: (String, LineMark.Color?) -> Void = { _, _ in }
}

/// 左に余白の線を引いたページ
private struct NotebookPage<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .background(alignment: .leading) {
                LookMargin().padding(.leading, margin)
            }
            .background { if model.settings.ruling == .grid { GridPaper() } }
            .frame(maxWidth: 820).frame(maxWidth: .infinity)
    }
}

/// AI が書いている途中の議事録。考えていることも、そのまま見せる。
struct DraftView: View {
    var draft: Processor.Draft
    @State private var position = ScrollPosition(edge: .bottom)
    /// 書き足された所を見せ続ける。上へ動かすとやめて、終わりまで戻すとまた続ける。
    @State private var isFollowing = true
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    var body: some View {
        let sections = MinutesText.sections(of: draft.minutes)
        ScrollView {
            NotebookPage {
                if !draft.thinking.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(draft.minutes.isEmpty ? "AI が考えていること" : "AI が考えたこと").font(.look(.headline))
                        ThinkingText(text: draft.thinking)
                    }
                    .padding(.leading, margin + 16).padding(.trailing, 24).padding(.top, 28)
                }
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    SectionView(section: section, context: NotebookContext(id: draft.lessonID))
                }
                Color.clear.frame(height: 40)
            }
        }
        .foregroundStyle(Paper.ink)
        .scrollPosition($position)
        .onScrollPhaseChange { _, phase, context in
            if phase == .tracking || phase == .interacting { isFollowing = false }
            if phase == .idle { isFollowing = context.geometry.visibleRect.maxY > context.geometry.contentSize.height - 80 }
        }
        .onChange(of: draft) { if isFollowing { position.scrollTo(edge: .bottom) } }
    }
}

/// AI が考えたこと。長くなるので、書き足された行だけが描き直されるように、1 行ずつ分ける。
private struct ThinkingText: View {
    var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in MarkedText(line) }
        }
        .font(.look(.callout))
        .lookFaint()
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 太字などの、行の中の飾りだけを読んで出す。readings なら、難しい漢字の言葉の後に、小さく読みを書く。
private struct MarkedText: View {
    private var text: AttributedString

    init(_ markdown: String, readings: Bool = false) {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var text = (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
        if readings {
            let plain = String(text.characters)
            // 後ろから入れると、前の場所がずれない
            for item in Furigana.items(in: plain).reversed() {
                let offset = plain.distance(from: plain.startIndex, to: item.range.upperBound)
                var note = AttributedString("（\(item.reading)）")
                note[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = Font.look(.caption)
                note[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = Paper.faint
                text.insert(note, at: text.index(text.startIndex, offsetByCharacters: offset))
            }
        }
        self.text = text
    }

    var body: some View { LookLine(text) }
}

/// 方眼
private struct GridPaper: View {
    private let step: CGFloat = 26

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x: CGFloat = 0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = 0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            context.stroke(path, with: .color(Paper.rule), lineWidth: 0.7)
        }
        .accessibilityHidden(true)
    }
}

private struct SectionView: View {
    var section: MinutesText.Section
    var context: NotebookContext
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    var body: some View {
        let isSupplement = section.heading == SubjectTemplate.supplement
        VStack(alignment: .leading, spacing: 0) {
            if !section.heading.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    LookHeading(section.heading, isOnMargin: true)
                    if isSupplement { Text("授業では話されていない内容").font(.look(.caption)).lookFaint() }
                    Spacer(minLength: 0)
                    if context.isRecorded {
                        Button { context.rewrite(section.heading) } label: {
                            LookIcon("wand.and.sparkles").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                        }
                        .lookFaint()
                        .accessibilityLabel("この所を直させる")
                    }
                }
                .padding(.leading, margin + 16).padding(.trailing, 24)
                .padding(.top, 22).padding(.bottom, 6)
            }
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .table(let rows): TableBlock(rows: rows).padding(.leading, margin + 16).padding(.trailing, 24).padding(.vertical, 8)
                case .line(let line):
                    LineView(
                        line: line, context: context, heading: section.heading, isHomework: section.heading == SubjectTemplate.homework,
                        isOwn: isOwn(line), isDoubtful: !isOwn(line) && context.doubtful.contains(MinutesText.lineKey(line)))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { if isSupplement { Paper.supplement.padding(.leading, margin + 2) } }
    }

    private enum Block {
        case line(String)
        case table([[String]])
    }

    /// 続いた表の行は、1 つの表にまとめる
    private var blocks: [Block] {
        var blocks: [Block] = []
        for line in section.lines where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            if MinutesText.isTableRow(line) {
                let cells = MinutesText.tableCells(line)
                if case .table(var rows) = blocks.last {
                    if let cells { rows.append(cells) }
                    blocks[blocks.count - 1] = .table(rows)
                } else {
                    blocks.append(.table(cells.map { [$0] } ?? []))
                }
            } else {
                blocks.append(.line(line))
            }
        }
        return blocks
    }

    private func isOwn(_ line: String) -> Bool {
        guard let aiLines = context.aiLines else { return false }
        return !aiLines.contains(MinutesText.lineKey(line))
    }
}

/// 行の頭の、終わったかどうかの印
private struct LineCheck: View {
    var isDone: Bool
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    var body: some View {
        let scale = min(max(textScale, 1), 1.8) * 0.8, middle = 6 * textScale
        LookCheck(isOn: isDone, scale: scale)
            .accessibilityElement()
            .accessibilityLabel(isDone ? "終わった" : "まだ")
            .alignmentGuide(.firstTextBaseline) { $0.height / 2 + middle }
    }
}

private struct LineView: View {
    var line: String
    var context: NotebookContext
    var heading: String
    var isHomework: Bool
    /// 自分で書いた行は、ペンで書いたような青にする
    var isOwn: Bool
    /// 授業の中に見つからない内容
    var isDoubtful: Bool
    @Environment(AppModel.self) private var model
    @State private var isRevealed = false
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    var body: some View {
        let note = NoteLine(line), key = MinutesText.lineKey(line)
        let ink: Color = isOwn ? Paper.pen : Paper.ink
        let doubt: Color = isDoubtful ? Paper.named("orange").opacity(0.1) : Color.clear
        let change: Color = context.changed.contains(key) ? Paper.named("purple").opacity(0.14) : Color.clear
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            // 時刻が続く時は、押し間違えないように離す
            VStack(alignment: .trailing, spacing: 12) {
                ForEach(Array(note.times.prefix(3).enumerated()), id: \.offset) { _, time in
                    TimeButton(time: time) { model.play(context.id, from: time) }.font(.look(.footnote))
                }
            }
            .frame(width: margin - 8, alignment: .trailing)
            .padding(.trailing, 24)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                marker(note)
                if isDoubtful {
                    Image(systemName: "questionmark.circle").foregroundStyle(Paper.named("orange")).accessibilityLabel("授業の中に見つかりません")
                }
                text(note)
            }
            .padding(.leading, CGFloat(note.indent) * 22)
            Spacer(minLength: 24)
        }
        .foregroundStyle(ink)
        .padding(.vertical, CGFloat(model.settings.lineGap.padding))
        .background(doubt)
        .background(change)
        .background(alignment: .leading) {
            if let color = context.marks[key] { color.tint.opacity(0.3).padding(.leading, margin + 8) }
        }
        .overlay(alignment: .bottom) { if model.settings.ruling == .lines { Rectangle().fill(Paper.rule).frame(height: 1) } }
        .contextMenu { choices(isMarked: context.marks[key] != nil) }
    }

    @ViewBuilder private func choices(isMarked: Bool) -> some View {
        Menu("マーカー", systemImage: "highlighter") {
            ForEach(LineMark.Color.allCases, id: \.self) { color in
                Button(color.label) { context.mark(line, color) }
            }
            if isMarked { Button("線を消す", role: .destructive) { context.mark(line, nil) } }
        }
        if context.isRecorded {
            Button("元の発言を見る", systemImage: "quote.bubble") { context.trace(line) }
            if !heading.isEmpty { Button("この所を書き直させる", systemImage: "wand.and.sparkles") { context.rewrite(heading) } }
            Button("やさしく言いかえる", systemImage: "face.smiling") { context.explain(line, true) }
            Button("くわしく説明する", systemImage: "text.magnifyingglass") { context.explain(line, false) }
        }
    }

    @ViewBuilder private func marker(_ note: NoteLine) -> some View {
        if isHomework, let homework {
            HomeworkCheck(item: homework)
        } else {
            switch note.kind {
            case .text, .heading: EmptyView()
            case .bullet: Text(Look.shared.design.bullet).foregroundStyle(Paper.accent).accessibilityHidden(true)
            case .number(let number): Text("\(number).")
            case .check(let done): LineCheck(isDone: done)
            }
        }
    }

    @ViewBuilder private func text(_ note: NoteLine) -> some View {
        if let steps = MinutesText.flow(line) {
            FlowLine(steps: steps)
        } else if context.isMath, MathText.hasMath(note.text) {
            MathText(text: note.text)
        } else if !context.hidden.isEmpty, !isRevealed, context.hidden.contains(where: { note.text.contains($0) }) {
            // 隠した言葉は、押すと見える
            Button { isRevealed = true } label: {
                Text(masked(note.text)).font(.look(note.kind == .heading ? .headline : .body)).lineSpacing(4).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            .accessibilityHint("押すと、隠した言葉が見えます")
        } else {
            MarkedText(note.text, readings: model.settings.showsReadings)
                .font(.look(note.kind == .heading ? .headline : .body))
                .lineSpacing(CGFloat(model.settings.lineGap.spacing))
                .textSelection(.enabled)
        }
    }

    /// 隠す言葉を、同じ長さの「■」にする
    private func masked(_ text: String) -> AttributedString {
        var plain = text.replacing("**", with: "")
        for word in context.hidden.sorted(by: { $0.count > $1.count }) where !word.isEmpty {
            plain = plain.replacingOccurrences(of: word, with: String(repeating: "■", count: word.count))
        }
        var result = AttributedString(plain)
        var rest = result.startIndex..<result.endIndex
        while let found = result[rest].range(of: "■") {
            result[found].foregroundColor = Paper.record
            rest = found.upperBound..<result.endIndex
        }
        return result
    }

    private var homework: Homework? {
        HomeworkExtractor.item(line).flatMap { model.library.homework[HomeworkExtractor.id(minutesId: context.id, text: $0.text)] }
    }
}

/// Markdown の表。1 行目を見出しにする。
private struct TableBlock: View {
    var rows: [[String]]

    var body: some View {
        let columns = rows.map(\.count).max() ?? 0
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(0..<columns, id: \.self) { column in cell(column < row.count ? row[column] : "", isHeader: index == 0) }
                    }
                }
            }
        }
    }

    private func cell(_ text: String, isHeader: Bool) -> some View {
        let font: Font = isHeader ? Font.look(.subheadline).bold() : Font.look(.subheadline)
        let back: Color = isHeader ? Paper.rule.opacity(0.5) : Color.clear
        return MarkedText(text).font(font).padding(8).frame(minWidth: 80, alignment: .leading).background(back).border(Paper.rule)
    }
}

/// 「A → B → C」を、矢印でつないだ箱にする
private struct FlowLine: View {
    var steps: [String]

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    if index > 0 { Image(systemName: "arrow.right").lookFaint().accessibilityHidden(true) }
                    MarkedText(step).padding(.horizontal, 10).padding(.vertical, 6).background(Paper.rule.opacity(0.4), in: .rect(cornerRadius: 8))
                }
            }
            .padding(.vertical, 2)
        }
        .accessibilityElement(children: .combine)
    }
}

/// 分数とルートを、教科書のように縦に並べて出す
struct MathText: View {
    var text: String

    static func hasMath(_ text: String) -> Bool { MathLayout.hasMath(text) }

    var body: some View {
        HStack(alignment: .center, spacing: 1) {
            ForEach(Array(MathLayout.pieces(text).enumerated()), id: \.offset) { _, piece in
                switch piece {
                case .text(let words): Text(words)
                case .fraction(let top, let bottom):
                    VStack(spacing: 1) {
                        Text(top).font(.look(.callout))
                        Rectangle().frame(height: 1)
                        Text(bottom).font(.look(.callout))
                    }
                    .fixedSize()
                    .padding(.horizontal, 2)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(bottom)分の\(top)")
                case .root(let inside):
                    HStack(spacing: 0) {
                        Text("√")
                        Text(inside).padding(.top, 2).overlay(alignment: .top) { Rectangle().frame(height: 1) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("ルート\(inside)")
                }
            }
        }
        .textSelection(.enabled)
    }
}

/// 自分のメモ。書いたらそのまま保存する。
private struct MemoEditor: View {
    var minutes: Minutes
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @FocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                LookHeading(SubjectTemplate.memo, isOnMargin: true)
                Spacer()
                // 録音か再生の今の時刻を、メモに付ける
                if let now {
                    IconButton("\(Clock.text(now)) を入れる", icon: "clock.badge") {
                        let start = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
                        text += start + "[\(Clock.text(now))] "
                        isFocused = true
                    }
                    .font(.look(.subheadline))
                }
            }
            .padding(.top, 22)
            TextField("ここに書いた文は青い字で残ります", text: $text, axis: .vertical)
                .lineLimit(4...).lineSpacing(4)
                .foregroundStyle(Paper.pen)
                .focused($isFocused)
            // 時刻を付けた行は、押すとその所から聞ける
            let timed = text.split(separator: "\n").map { NoteLine(String($0)) }.filter { !$0.times.isEmpty }
            ForEach(Array(timed.enumerated()), id: \.offset) { _, note in
                Button { model.play(minutes.id, from: note.times[0]) } label: {
                    LookLabel("\(Clock.text(note.times[0]))　\(note.text)", icon: "play.circle").lineCap(1).padding(.vertical, 6).contentShape(.rect)
                }
                .font(.look(.subheadline))
                .disabled(model.lessons.audioURL(minutes.id) == nil)
            }
        }
        .padding(.leading, margin + 16).padding(.trailing, 24).padding(.bottom, 40)
        .onAppear { text = MinutesText.memo(in: minutes.body) }
        .onChange(of: minutes.body) { _, body in
            if !isFocused { text = MinutesText.memo(in: body) }
        }
        .task(id: text) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { save() }
        }
        .onDisappear(perform: save)
    }

    /// 再生か録音をしている時の、今の時刻
    private var now: Double? {
        if model.player.lessonID == minutes.id { return model.player.time }
        if model.recorder.lesson?.id == minutes.id { return model.recorder.seconds }
        return nil
    }

    private func save() {
        guard var latest = model.library.minutes[minutes.id] else { return }
        let memo = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard memo != MinutesText.memo(in: latest.body) else { return }
        latest.body = MinutesText.settingMemo(memo, in: latest.body)
        model.attempt { try model.library.save(latest) }
    }
}

/// AI が MCP で議事録を直した時に出す。元に戻すか、そのまま使うかを選ぶ。
private struct AIRevisionBanner: View {
    let revision: AIRevision
    var decide: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LookLabel("AI が \(revision.at.formatted(date: .abbreviated, time: .shortened)) にこの議事録を直しました。紫の行が直した所です。", icon: "sparkles")
                .font(.look(.subheadline))
            HStack {
                IconButton("元に戻す", icon: "arrow.uturn.backward") { decide(true) }
                    .buttonStyle(.look)
                IconButton("このまま使う", icon: "checkmark") { decide(false) }
                    .buttonStyle(.lookMain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookNotice(seed: 4)
    }
}
