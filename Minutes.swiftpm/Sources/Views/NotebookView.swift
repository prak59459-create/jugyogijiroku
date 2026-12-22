import SwiftUI

/// 議事録をノートのように表示する。左の余白に録音の時刻、右に本文。
struct NotebookView: View {
    var minutes: Minutes
    @Environment(AppModel.self) private var model
    @State private var aiLines: Set<String>?

    static let marginWidth: CGFloat = 76

    var body: some View {
        let sections = MinutesText.sections(of: minutes.body).filter { $0.heading != SubjectTemplate.memo }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    SectionView(minutes: minutes, section: section, aiLines: aiLines)
                }
                MemoEditor(minutes: minutes)
            }
            .background(alignment: .leading) {
                Rectangle().fill(Paper.margin).frame(width: 1.5).padding(.leading, NotebookView.marginWidth)
            }
            .frame(maxWidth: 820).frame(maxWidth: .infinity)
        }
        .foregroundStyle(Paper.ink)
        .task(id: minutes) { aiLines = model.library.aiLines(minutes.id) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Text("\(String(minutes.date.year))年\(minutes.date.label)")
                Text(periodLabel(minutes.period))
                SubjectLabel(subject: minutes.subject)
            }
            .foregroundStyle(.secondary)
            Text(minutes.title).font(.title.bold())
        }
        .padding(.leading, NotebookView.marginWidth + 16).padding(.trailing, 24)
        .padding(.top, 28).padding(.bottom, 12)
    }
}

private struct SectionView: View {
    var minutes: Minutes
    var section: MinutesText.Section
    var aiLines: Set<String>?

    var body: some View {
        let isSupplement = section.heading == SubjectTemplate.supplement
        VStack(alignment: .leading, spacing: 0) {
            if !section.heading.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(section.heading).font(.title3.bold())
                    if isSupplement { Text("授業では話されていない内容").font(.caption).foregroundStyle(.secondary) }
                }
                .padding(.leading, NotebookView.marginWidth + 16)
                .padding(.top, 22).padding(.bottom, 6)
            }
            ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
                if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                    LineView(minutes: minutes, line: line, isHomework: section.heading == SubjectTemplate.homework, isOwn: isOwn(line))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { if isSupplement { Paper.supplement.padding(.leading, NotebookView.marginWidth + 2) } }
    }

    private func isOwn(_ line: String) -> Bool {
        guard let aiLines else { return false }
        return !aiLines.contains(MinutesText.lineKey(line))
    }
}

private struct LineView: View {
    var minutes: Minutes
    var line: String
    var isHomework: Bool
    /// 自分で書いた行は、ペンで書いたような青にする
    var isOwn: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        let note = NoteLine(line)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            VStack(alignment: .trailing, spacing: 2) {
                ForEach(Array(note.times.prefix(3).enumerated()), id: \.offset) { _, time in
                    Button(Clock.text(time)) { model.play(minutes.id, from: time) }
                        .font(.footnote.monospacedDigit())
                        .accessibilityLabel("\(Clock.text(time)) から再生")
                }
            }
            .frame(width: NotebookView.marginWidth - 8, alignment: .trailing)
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
            case .bullet: Text("•")
            case .number(let number): Text("\(number).")
            case .check(let done): Image(systemName: done ? "checkmark.square" : "square")
            }
        }
    }

    @ViewBuilder private func text(_ note: NoteLine) -> some View {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        Text((try? AttributedString(markdown: note.text, options: options)) ?? AttributedString(note.text))
            .font(note.kind == .heading ? .headline : .body)
            .lineSpacing(4)
            .textSelection(.enabled)
    }

    private var homework: Homework? {
        HomeworkExtractor.item(line).flatMap { model.library.homework[HomeworkExtractor.id(minutesId: minutes.id, text: $0.text)] }
    }
}

/// 自分のメモ。書いたらそのまま保存する。
private struct MemoEditor: View {
    var minutes: Minutes
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(SubjectTemplate.memo).font(.title3.bold()).padding(.top, 22)
            TextField("ここに書いた文は青い字で残ります", text: $text, axis: .vertical)
                .lineLimit(4...).lineSpacing(4)
                .foregroundStyle(Paper.pen)
                .focused($isFocused)
        }
        .padding(.leading, NotebookView.marginWidth + 16).padding(.trailing, 24).padding(.bottom, 40)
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
