import MinutesCore
import MinutesLook
import MinutesModel
import MinutesNotebook
import SwiftUI

/// 録音中の画面。授業中はほとんど触らないので、見ないでも押せる大きさのボタンを並べる。
struct RecordingView: View {
    @Environment(AppModel.self) private var model
    @State private var size = CGSize.zero

    var body: some View {
        TimelineView(.everyMinute) { context in
            RecordingFrame(size: size, progress: progress(context.date)) {
                RecordingHeader()
            } clock: {
                RecordingClock()
            } note: {
                RecordingNote()
            } live: {
                LiveTranscript()
            } marks: {
                MarkButtons()
            } tools: {
                SpeakerPicker()
                MicrophoneMenu()
                BoardCameraButton()
            } stops: {
                StopButtons()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onBackdrop()
        .wearsLook()
    }

    /// 授業のどこまで来たか。時間割にない時は nil。
    private func progress(_ now: Date) -> Double? {
        guard let lesson = model.recorder.lesson, let slot = model.settings.timetable.slots(on: lesson.date).first(where: { $0.id == lesson.period }) else { return nil }
        let start = Double(slot.period.start), length = Double(max(slot.period.end - slot.period.start, 1))
        return min(max((Double(Timetable.minutes(of: now)) - start) / length, 0), 1)
    }
}

private struct RecordingHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder
        HStack(spacing: 14) {
            if let lesson = recorder.lesson {
                if let icon = SubjectLabel.icon(of: lesson.subject, in: model.settings.templates) {
                    LookIcon(icon).font(.title).foregroundStyle(SubjectLabel.color(of: lesson.subject, in: model.settings.templates))
                }
                LookTitle(lesson.subject, .page)
                Text(periodLabel(lesson.period)).foregroundStyle(.secondary)
                LookLamp(text: recorder.label, isRunning: recorder.state == .recording && !recorder.isResting)
                Spacer(minLength: 0)
                if let end = lesson.autoStopAt {
                    Text("\(end.formatted(date: .omitted, time: .shortened)) に自動で終わります").foregroundStyle(.secondary)
                }
            }
            Button("小さくする", systemImage: "chevron.down") { model.showsRecorder = false }
                .labelStyle(.iconOnly).buttonStyle(.look)
        }
    }
}

private struct RecordingClock: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder, isRunning = recorder.state == .recording
        VStack(spacing: 6) {
            LookClock(text: Clock.text(recorder.seconds), isRunning: isRunning)
            LookWave(level: Double(recorder.level), isRunning: isRunning)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("音の大きさ")
                .accessibilityValue("\(Int(recorder.level * 100))%")
        }
    }
}

/// 録音の様子。困ったことがある時は、授業中でも気付くように大きく出す。
private struct RecordingNote: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder
        if let problem = recorder.problem {
            box(problem, icon: "exclamationmark.triangle.fill", color: Paper.record)
        } else if let warning = recorder.warning {
            box(warning, icon: "ear", color: Paper.named("orange"))
        } else {
            Text(recorder.isResting
                ? "声がしなくなったので、書くのを休んでいます。声がしたら、その少し前から続きを録ります。"
                : "画面が暗くなっても、録音は続きます。電源ボタンで画面を消すか、ほかのアプリに移ると、その間は録音できません。")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func box(_ text: String, icon: String, color: Color) -> some View {
        Label { Text(text) } icon: { LookIcon(icon).foregroundStyle(color) }
            .font(.headline)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.15), in: .rect(cornerRadius: 14))
    }
}

/// 印のボタン。押し間違えた時は、長く押すと 1 つ消せる。
private struct MarkButtons: View {
    var body: some View {
        let kinds = Mark.Kind.allCases
        VStack(spacing: 14) {
            ForEach([0, 2], id: \.self) { first in
                HStack(spacing: 14) {
                    ForEach(kinds[first..<first + 2], id: \.self) { MarkButton(kind: $0) }
                }
            }
        }
    }
}

private struct MarkButton: View {
    var kind: Mark.Kind
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder, count = recorder.count(of: kind)
        Button(kind.label) { recorder.mark(kind) }
            .buttonStyle(MarkTileStyle(name: kind.rawValue, label: kind.label, count: count))
            .accessibilityLabel("\(kind.label) \(count)")
            .accessibilityHint("今の所に印を付けます")
            .contextMenu {
                if count > 0 { Button("1つ消す", systemImage: "arrow.uturn.backward") { recorder.unmark(kind) } }
            }
    }
}

private struct SpeakerPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder
        LookSegments(label: "話している人", choices: Speaker.allCases.map { ($0, $0.label) }, selection: Binding(get: { recorder.speaker }, set: { recorder.setSpeaker($0) }))
    }
}

private struct MicrophoneMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder, current = recorder.microphone
        Menu {
            Section("AirPods や USB のマイクをつなぐと、ここで選べます。") {
                ForEach(recorder.microphones) { microphone in
                    Button(microphone.name, systemImage: microphone == current ? "checkmark" : microphone.icon) { recorder.use(microphone) }
                }
            }
        } label: {
            LookLabel(current?.name ?? "マイク", icon: current?.icon ?? "mic").lineCap(1).frame(maxWidth: .infinity)
        }
        .menuStyle(.button).buttonStyle(.look)
        .accessibilityLabel("マイク: \(current?.name ?? "なし")")
    }
}

private struct StopButtons: View {
    @Environment(AppModel.self) private var model
    @State private var confirmsStop = false

    var body: some View {
        // 文字が大きくて横に並ばない時は、縦に並べる
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { buttons }
            VStack(spacing: 12) { buttons }
        }
        .controlSize(.large)
        .confirmationDialog("録音を終えますか？", isPresented: $confirmsStop, titleVisibility: .visible) {
            Button("録音を終える", role: .destructive) { model.recorder.stop() }
        }
    }

    @ViewBuilder private var buttons: some View {
        let recorder = model.recorder
        if recorder.state == .recording {
            Button { recorder.pause() } label: {
                LookLabel("一時停止", icon: "pause.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.look)
        } else {
            Button { recorder.resume() } label: {
                LookLabel("再開", icon: "record.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.lookMain(Paper.record))
        }
        Button { confirmsStop = true } label: {
            LookLabel("終える", icon: "stop.fill").frame(maxWidth: .infinity)
        }
        .buttonStyle(.look(Paper.record))
    }
}

private struct LiveTranscript: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if let note { Text(note).foregroundStyle(.secondary) }
                ForEach(recorder.utterances) { utterance in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(Clock.text(utterance.start)) \(utterance.speaker.label)").foregroundStyle(.secondary).monospacedDigit()
                        Text(utterance.text)
                    }
                }
                if !recorder.pending.isEmpty { Text(recorder.pending).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .defaultScrollAnchor(.bottom)
        .lookCard(seed: 21)
    }

    private var note: String? {
        switch model.recorder.live {
        case .running: model.recorder.utterances.isEmpty ? "話し始めると、ここに文字が出ます。" : nil
        case .off: "文字起こしは授業の後に行います。"
        case .starting: "文字起こしを準備しています。"
        case .savingPower: "電池を節約するため、文字起こしは授業の後に行います。"
        case .failed(let reason): "\(reason) 録音は続いています。文字起こしは授業の後に行います。"
        }
    }
}

/// ほかの画面を見ている間、下に出す
struct RecordingBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder
        VStack(alignment: .leading, spacing: 8) {
            if let text = recorder.problem ?? recorder.warning {
                Label { Text(text) } icon: { LookIcon("exclamationmark.triangle.fill").foregroundStyle(Paper.named("orange")) }.font(.subheadline)
            }
            HStack(spacing: 16) {
                Button { model.showsRecorder = true } label: {
                    HStack(spacing: 12) {
                        LookIcon(recorder.state == .recording ? "record.circle" : "pause.fill").foregroundStyle(Paper.record).font(.title2)
                        Text(recorder.lesson?.subject ?? "").font(Look.shared.font(20, relativeTo: .headline))
                        Text(recorder.state == .recording ? "録音中" : "停止中").foregroundStyle(.secondary)
                        Text(Clock.text(recorder.seconds)).monospacedDigit()
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                Button("大事な所", systemImage: Mark.Kind.important.icon) { recorder.mark() }.buttonStyle(.look)
                Menu("ほかの印", systemImage: "ellipsis") {
                    ForEach(Mark.Kind.allCases.filter { $0 != .important }, id: \.self) { kind in
                        Button("\(kind.label) \(recorder.count(of: kind))", systemImage: kind.icon) { recorder.mark(kind) }
                    }
                }
                .labelStyle(.iconOnly).buttonStyle(.look)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .lookBar()
    }
}

/// 時間割の授業が始まる時刻に、録音するかを聞く
struct BellBar: View {
    var slot: Timetable.Slot
    @Environment(AppModel.self) private var model

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                question
                Spacer(minLength: 0)
                buttons
            }
            VStack(alignment: .leading, spacing: 12) {
                question
                HStack(spacing: 16) { buttons }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookBar()
    }

    private var question: some View {
        LookLabel("\(periodLabel(slot.period.number))、\(slot.subject)の時間です。録音しますか？", icon: "bell.fill").font(.headline)
    }

    @ViewBuilder private var buttons: some View {
        Button("今回はしない") { model.bell.skip() }.buttonStyle(.look)
        Button { model.bell.accept() } label: { LookLabel("録音する", icon: "mic.fill") }.buttonStyle(.lookMain(Paper.record))
    }
}
