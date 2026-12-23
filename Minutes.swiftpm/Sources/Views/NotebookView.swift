import SwiftUI

/// 議事録をノートのように表示する。左の余白に録音の時刻、右に本文。
struct NotebookView: View {
    var minutes: Minutes
    @Environment(AppModel.self) private var model
    @State private var aiLines: Set<String>?
    @State private var thinking: String?
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    /// 左の余白の幅。文字を大きくすると、時刻が入るように広がる。
    static let marginWidth: CGFloat = 76

    var body: some View {
        let sections = MinutesText.sections(of: minutes.body).filter { $0.heading != SubjectTemplate.memo }
        ScrollView {
            NotebookPage {
                header
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    SectionView(id: minutes.id, section: section, aiLines: aiLines)
                }
                MemoEditor(minutes: minutes)
                if let thinking {
                    DisclosureGroup("AI が考えたこと") { ThinkingText(text: thinking).padding(.top, 10) }
                        .tint(Color.secondary)
                        .padding(.leading, margin + 16).padding(.trailing, 24).padding(.bottom, 40)
                }
            }
        }
        .foregroundStyle(Paper.ink)
        .task(id: minutes) {
            aiLines = model.library.aiLines(minutes.id)
            thinking = model.lessons.thinking(minutes.id)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Text("\(String(minutes.date.year))年\(minutes.date.label)")
                Text(periodLabel(minutes.period))
                SubjectLabel(subject: minutes.subject)
            }
            .foregroundStyle(.secondary)
            Text(minutes.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
        }
        .padding(.leading, margin + 16).padding(.trailing, 24)
        .padding(.top, 28).padding(.bottom, 12)
    }
}

/// 左に余白の線を引いたページ
private struct NotebookPage<Content: View>: View {
    @ViewBuilder var content: Content
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .background(alignment: .leading) {
                Rectangle().fill(Paper.margin).frame(width: 1.5).padding(.leading, margin)
            }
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
                        Text(draft.minutes.isEmpty ? "AI が考えていること" : "AI が考えたこと").font(.headline)
                        ThinkingText(text: draft.thinking)
                    }
                    .padding(.leading, margin + 16).padding(.trailing, 24).padding(.top, 28)
                }
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    SectionView(id: draft.lessonID, section: section, aiLines: nil)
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
            ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in Text(markdown: line) }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension Text {
    /// 太字などの、行の中の飾りだけを読む
    init(markdown: String) {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        self.init((try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown))
    }
}

private struct SectionView: View {
    let id: String
    var section: MinutesText.Section
    var aiLines: Set<String>?
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    var body: some View {
        let isSupplement = section.heading == SubjectTemplate.supplement
        VStack(alignment: .leading, spacing: 0) {
            if !section.heading.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(section.heading).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    if isSupplement { Text("授業では話されていない内容").font(.caption).foregroundStyle(.secondary) }
                }
                .padding(.leading, margin + 16)
                .padding(.top, 22).padding(.bottom, 6)
            }
            ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
                if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                    LineView(id: id, line: line, isHomework: section.heading == SubjectTemplate.homework, isOwn: isOwn(line))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { if isSupplement { Paper.supplement.padding(.leading, margin + 2) } }
    }

    private func isOwn(_ line: String) -> Bool {
        guard let aiLines else { return false }
        return !aiLines.contains(MinutesText.lineKey(line))
    }
}

private struct LineView: View {
    let id: String
    var line: String
    var isHomework: Bool
    /// 自分で書いた行は、ペンで書いたような青にする
    var isOwn: Bool
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .footnote) private var margin = NotebookView.marginWidth

    var body: some View {
        let note = NoteLine(line)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            VStack(alignment: .trailing, spacing: 2) {
                ForEach(Array(note.times.prefix(3).enumerated()), id: \.offset) { _, time in
                    Button(Clock.text(time)) { model.play(id, from: time) }
                        .font(.footnote.monospacedDigit())
                        .accessibilityLabel("\(Clock.text(time)) から再生")
                }
            }
            .frame(width: margin - 8, alignment: .trailing)
            .padding(.trailing, 24)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                marker(note)
                text(note)
            }
            .padding(.leading, CGFloat(note.indent) * 22)
            Spacer(minLength: 24)
        }
        .foregroundStyle(isOwn ? Paper.pen : Paper.ink)
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(Paper.rule).frame(height: 1) }
    }

    @ViewBuilder private func marker(_ note: NoteLine) -> some View {
        if isHomework, let homework {
            HomeworkCheck(item: homework)
        } else {
            switch note.kind {
            case .text, .heading: EmptyView()
            case .bullet: Text("•").accessibilityHidden(true)
            case .number(let number): Text("\(number).")
            case .check(let done): Image(systemName: done ? "checkmark.square" : "square").accessibilityLabel(done ? "終わった" : "まだ")
            }
        }
    }

    @ViewBuilder private func text(_ note: NoteLine) -> some View {
        Text(markdown: note.text)
            .font(note.kind == .heading ? .headline : .body)
            .lineSpacing(4)
            .textSelection(.enabled)
    }

    private var homework: Homework? {
        HomeworkExtractor.item(line).flatMap { model.library.homework[HomeworkExtractor.id(minutesId: id, text: $0.text)] }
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
            Text(SubjectTemplate.memo).font(.title3.bold()).accessibilityAddTraits(.isHeader).padding(.top, 22)
            TextField("ここに書いた文は青い字で残ります", text: $text, axis: .vertical)
                .lineLimit(4...).lineSpacing(4)
                .foregroundStyle(Paper.pen)
                .focused($isFocused)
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

    private func save() {
        guard var latest = model.library.minutes[minutes.id] else { return }
        let memo = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard memo != MinutesText.memo(in: latest.body) else { return }
        latest.body = MinutesText.settingMemo(memo, in: latest.body)
        model.attempt { try model.library.save(latest) }
    }
}
