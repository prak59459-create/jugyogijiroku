import MinutesCore
import MinutesEngine
import MinutesModel
import MinutesNotebook
import SwiftUI

/// 録音中の画面。授業中はほとんど触らないので、見ないでも押せる大きさのボタンを並べる。
struct RecordingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var size = CGSize.zero

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // とても大きい文字では 1 画面に入らないので、操作を先に出し、残りは送って見る
                ScrollView {
                    VStack(spacing: 20) {
                        RecordingHeader()
                        RecordingClock()
                        StopButtons()
                        MarkButtons().frame(height: 640)
                        RecordingNote()
                        SpeakerPicker()
                        MicrophoneMenu()
                        BoardCameraButton()
                        LiveTranscript().frame(height: 480)
                    }
                }
            } else if size.width > size.height {
                VStack(spacing: 20) {
                    RecordingHeader()
                    HStack(spacing: 24) {
                        VStack(spacing: 16) {
                            RecordingClock()
                            RecordingNote()
                            LiveTranscript()
                        }
                        controls.frame(width: max(400, size.width * 0.42))
                    }
                }
            } else {
                VStack(spacing: 20) {
                    RecordingHeader()
                    RecordingClock()
                    RecordingNote()
                    LiveTranscript()
                    controls.frame(height: size.height * 0.45)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .background(Paper.page)
    }

    private var controls: some View {
        VStack(spacing: 16) {
            MarkButtons()
            HStack(spacing: 16) {
                SpeakerPicker()
                MicrophoneMenu()
                BoardCameraButton()
            }
            StopButtons()
        }
    }
}

private struct RecordingHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let lesson = model.recorder.lesson {
                SubjectLabel(subject: lesson.subject).font(.title.bold())
                Text(periodLabel(lesson.period)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if let end = lesson.autoStopAt {
                    Text("\(end.formatted(date: .omitted, time: .shortened)) に自動で終わります").foregroundStyle(.secondary)
                }
            }
            Button("小さくする", systemImage: "chevron.down") { model.showsRecorder = false }
                .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
        }
    }
}

private struct RecordingClock: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder
        VStack(spacing: 8) {
            Text(Clock.text(recorder.seconds)).font(.system(size: 64, weight: .medium, design: .rounded)).monospacedDigit()
            Capsule().fill(Paper.rule).frame(width: 280, height: 8)
                .overlay(alignment: .leading) {
                    Capsule().fill(recorder.state == .recording ? Color.red : .gray).frame(width: 280 * CGFloat(recorder.level))
                }
                .accessibilityElement()
                .accessibilityLabel("音の大きさ")
                .accessibilityValue("\(Int(recorder.level * 100))%")
            Text(recorder.label).foregroundStyle(recorder.state == .recording && !recorder.isResting ? Color.red : .secondary)
        }
    }
}

/// 録音の様子。困ったことがある時は、授業中でも気付くように大きく出す。
private struct RecordingNote: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder
        if let problem = recorder.problem {
            box(problem, icon: "exclamationmark.triangle.fill", color: .red)
        } else if let warning = recorder.warning {
            box(warning, icon: "ear", color: .orange)
        } else {
            Text(recorder.isResting
                ? "声がしなくなったので、書くのを休んでいます。声がしたら、その少し前から続きを録ります。"
                : "画面が暗くなっても、録音は続きます。電源ボタンで画面を消すか、ほかのアプリに移ると、その間は録音できません。")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func box(_ text: String, icon: String, color: Color) -> some View {
        Label { Text(text) } icon: { Image(systemName: icon).foregroundStyle(color) }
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
        Button { recorder.mark(kind) } label: {
            VStack(spacing: 8) {
                Image(systemName: kind.icon).font(.largeTitle)
                Text(kind.label).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.5)
                Text("\(count)").font(.title3).monospacedDigit()
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(MarkStyle(color: kind.color))
        .accessibilityLabel("\(kind.label) \(count)")
        .accessibilityHint("今の所に印を付けます")
        .contextMenu {
            if count > 0 { Button("1つ消す", systemImage: "arrow.uturn.backward") { recorder.unmark(kind) } }
        }
    }
}

private struct MarkStyle: ButtonStyle {
    var color: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .background(color, in: .rect(cornerRadius: 20))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct SpeakerPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let recorder = model.recorder
        Picker("話している人", selection: Binding(get: { recorder.speaker }, set: { recorder.setSpeaker($0) })) {
            ForEach(Speaker.allCases, id: \.self) { Text($0.label) }
        }
        .pickerStyle(.segmented)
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
            Label(current?.name ?? "マイク", systemImage: current?.icon ?? "mic").lineCap(1).frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.bordered)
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
        .font(.headline)
        .confirmationDialog("録音を終えますか？", isPresented: $confirmsStop, titleVisibility: .visible) {
            Button("録音を終える", role: .destructive) { model.recorder.stop() }
        }
    }

    @ViewBuilder private var buttons: some View {
        let recorder = model.recorder
        if recorder.state == .recording {
            Button { recorder.pause() } label: {
                Label("一時停止", systemImage: "pause.fill").frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
        } else {
            Button { recorder.resume() } label: {
                Label("再開", systemImage: "record.circle").frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent).tint(.red)
        }
        Button { confirmsStop = true } label: {
            Label("終える", systemImage: "stop.fill").frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.bordered).tint(.red)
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
        .background(Paper.card, in: .rect(cornerRadius: 14))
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
                Label { Text(text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }.font(.subheadline)
            }
            HStack(spacing: 16) {
                Button { model.showsRecorder = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: recorder.state == .recording ? "record.circle" : "pause.circle")
                            .foregroundStyle(.red).font(.title2)
                        Text(recorder.lesson?.subject ?? "").font(.headline)
                        Text(recorder.state == .recording ? "録音中" : "停止中").foregroundStyle(.secondary)
                        Text(Clock.text(recorder.seconds)).monospacedDigit()
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                Button("大事な所", systemImage: Mark.Kind.important.icon) { recorder.mark() }.buttonStyle(.bordered).tint(.orange)
                Menu("ほかの印", systemImage: "ellipsis") {
                    ForEach(Mark.Kind.allCases.filter { $0 != .important }, id: \.self) { kind in
                        Button("\(kind.label) \(recorder.count(of: kind))", systemImage: kind.icon) { recorder.mark(kind) }
                    }
                }
                .labelStyle(.iconOnly).buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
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
        .background(.bar)
    }

    private var question: some View {
        Label("\(periodLabel(slot.period.number))、\(slot.subject)の時間です。録音しますか？", systemImage: "bell.fill").font(.headline)
    }

    @ViewBuilder private var buttons: some View {
        Button("今回はしない") { model.bell.skip() }.buttonStyle(.bordered)
        Button("録音する", systemImage: "mic.fill") { model.bell.accept() }.buttonStyle(.borderedProminent).tint(.red)
    }
}
