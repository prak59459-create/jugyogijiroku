import SwiftUI

/// 録音中の画面。授業中はほとんど触らないので、操作は大きく少なくする。
struct RecordingView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmsStop = false

    var body: some View {
        let recorder = model.recorder
        VStack(spacing: 20) {
            header
            RecordingClock()
            if let problem = recorder.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            } else {
                Text("画面を消したり、ほかのアプリに移ったりすると、その間は録音できません。").font(.subheadline).foregroundStyle(.secondary)
            }
            LiveTranscript()
            controls
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paper.page)
        .confirmationDialog("録音を終えますか？", isPresented: $confirmsStop, titleVisibility: .visible) {
            Button("録音を終える", role: .destructive) { recorder.stop() }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            if let lesson = model.recorder.lesson {
                SubjectLabel(subject: lesson.subject).font(.title.bold())
                Text(periodLabel(lesson.period)).foregroundStyle(.secondary)
                Spacer()
                if let end = lesson.autoStopAt {
                    Text("\(end.formatted(date: .omitted, time: .shortened)) に自動で終わります").foregroundStyle(.secondary)
                }
            }
            Button("小さくする", systemImage: "chevron.down") { model.showsRecorder = false }
                .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
        }
    }

    private var controls: some View {
        let recorder = model.recorder
        return HStack(spacing: 20) {
            Picker("話している人", selection: Binding(get: { recorder.speaker }, set: { recorder.setSpeaker($0) })) {
                ForEach(Speaker.allCases, id: \.self) { Text($0.label) }
            }
            .pickerStyle(.segmented).frame(maxWidth: 200)

            Button { recorder.mark() } label: {
                Label("大事な所 \(recorder.lesson?.marks.count ?? 0)", systemImage: "star.fill").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent).tint(.orange)

            if recorder.state == .recording {
                Button { recorder.pause() } label: {
                    Label("一時停止", systemImage: "pause.fill").frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
            } else {
                Button { recorder.resume() } label: {
                    Label("再開", systemImage: "record.circle").frame(minHeight: 44)
                }
                .buttonStyle(.borderedProminent).tint(.red)
            }

            Button { confirmsStop = true } label: {
                Label("終える", systemImage: "stop.fill").frame(minHeight: 44)
            }
            .buttonStyle(.bordered).tint(.red)
        }
        .font(.headline)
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
                .accessibilityLabel("音の大きさ")
            Text(label).foregroundStyle(recorder.state == .recording ? Color.red : .secondary)
        }
    }

    private var label: String {
        switch model.recorder.state {
        case .idle: ""
        case .recording: "録音中"
        case .paused: "一時停止中"
        case .interrupted: "録音が止まっています"
        }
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
        HStack(spacing: 16) {
            Button { model.showsRecorder = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: recorder.state == .recording ? "record.circle" : "pause.circle")
                        .foregroundStyle(.red).font(.title2)
                    Text(recorder.lesson?.subject ?? "").font(.headline)
                    Text(recorder.state == .recording ? "録音中" : "停止中").foregroundStyle(.secondary)
                    Text(Clock.text(recorder.seconds)).monospacedDigit()
                    Spacer()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button("大事な所", systemImage: "star.fill") { recorder.mark() }.buttonStyle(.bordered).tint(.orange)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.bar)
    }
}
