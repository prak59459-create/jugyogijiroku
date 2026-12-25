import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

/// 録音の始めと終わりの、いらない所を切り取る
struct TrimView: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var start = 0.0
    @State private var end = 0.0
    /// 音の大きさの移り変わり（0 から 1）。読み終わるまでは nil。
    @State private var levels: [Float]?
    /// 授業の始まりと終わりの見当
    @State private var suggestion: ClosedRange<Double>?
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            LookForm {
                Section {
                    Waveform(levels: levels, kept: kept, now: model.player.lessonID == id ? model.player.time / max(length, 1) : nil)
                        .frame(height: 120)
                    edge("始まり", $start, in: 0...max(end - 1, 1), from: start)
                    edge("終わり", $end, in: min(start + 1, length - 1)...max(length, 1), from: max(end - 5, start))
                    if let suggestion, suggestion != start...end {
                        Button("授業の所だけにする（\(Clock.text(suggestion.lowerBound))〜\(Clock.text(suggestion.upperBound))）", systemImage: "wand.and.sparkles") {
                            start = suggestion.lowerBound
                            end = suggestion.upperBound
                        }
                    }
                } footer: {
                    Text("残るのは \(Clock.text(end - start))、切り取るのは \(Clock.text(length - (end - start))) です。議事録と文字起こしの時刻もそろえます。")
                }
                Section {
                    Text(model.backup.place == nil ? "切り取った所は、元に戻せません。" : "切り取る前の録音は、保存先の「ゴミ箱」に30日の間残ります。").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("始めと終わりを切り取る")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isWorking {
                        ProgressView()
                    } else {
                        Button("切り取る") { trim() }.disabled(end - start > length - 0.5 || end - start < 1)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isWorking)
        .onDisappear { if model.player.lessonID == id { model.player.pause() } }
        .task { await read() }
    }

    private var length: Double { model.lessons.lessons[id]?.duration ?? 0 }

    /// 残す所（全体を 1 とした割合）
    private var kept: ClosedRange<Double> { length > 0 && start <= end ? start / length...end / length : 0...1 }

    /// 端の位置と、その所を聞くボタン
    private func edge(_ name: String, _ value: Binding<Double>, in range: ClosedRange<Double>, from time: Double) -> some View {
        HStack(spacing: 14) {
            Text(name)
            Slider(value: value, in: range) { Text(name) }
            Text(Clock.text(value.wrappedValue)).monospacedDigit()
            Button("\(name)を聞く", systemImage: "play.circle") { model.play(id, from: time) }.labelStyle(.iconOnly).buttonStyle(.borderless).font(.title2)
        }
    }

    private func read() async {
        end = length
        if let lesson = model.lessons.lessons[id], let transcript = model.lessons.transcript(id), transcript.complete {
            let range = model.classRange(of: lesson, in: transcript)
            // ほとんど変わらない時は、すすめない
            if range.lowerBound > 20 || range.upperBound < length - 20 { suggestion = range }
        }
        guard let url = model.lessons.audioURL(id) else { return }
        let step = max(length / 400, 0.1)
        levels = await Task.detached(priority: .userInitiated) { () -> [Float] in
            let levels = (try? Loudness.levels(of: url, every: step)) ?? [], sorted = levels.sorted()
            guard let top = sorted.last else { return [] }
            let floor = sorted[sorted.count / 10], span = max(top - floor, 1)
            return levels.map { min(max(($0 - floor) / span, 0.02), 1) }
        }.value
    }

    private func trim() {
        isWorking = true
        Task {
            do {
                try await model.editor.trim(id, to: start...end)
                dismiss()
            } catch {
                model.report(error)
            }
            isWorking = false
        }
    }
}

/// 音の大きさの移り変わり。残す所を濃く描く。
private struct Waveform: View {
    var levels: [Float]?
    /// 残す所と、再生している所（全体を 1 とした割合）
    var kept: ClosedRange<Double>
    var now: Double?

    var body: some View {
        let bright: Color = Paper.accent, dull: Color = Paper.faint.opacity(0.4), line: Color = Paper.record
        if let levels {
            Canvas { context, size in
                let width = size.width / CGFloat(max(levels.count, 1))
                for (index, level) in levels.enumerated() {
                    let place = Double(index) / Double(levels.count), height = size.height * CGFloat(level)
                    let bar = CGRect(x: CGFloat(index) * width, y: (size.height - height) / 2, width: max(width * 0.7, 1), height: height)
                    context.fill(Path(bar), with: .color(kept.contains(place) ? bright : dull))
                }
                if let now {
                    context.fill(Path(CGRect(x: size.width * CGFloat(now), y: 0, width: 2, height: size.height)), with: .color(line))
                }
            }
            .accessibilityHidden(true)
        } else {
            ProgressView("音を読んでいます").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
