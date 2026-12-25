import CoreTransferable
import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// うまく動かない時に見るページ。この iPad での速さとメモリの記録、画面が消えないかの試験、記録の書き出し。
struct DevicePage: View {
    @Environment(AppModel.self) private var model
    @State private var isLatest = false

    var body: some View {
        LookForm {
            Section {
                ShareLink(item: DeviceReport(head: report), preview: SharePreview(DeviceReport.name)) {
                    Label("動作の記録を書き出す", systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text("うまく動かない時に、この記録を渡すと、原因を調べられます。授業の中身、題名、名前、API キーは入りません。")
            }
            WakeSection(test: model.wakeTest)
            Section {
                ForEach(facts, id: \.name) { LabeledContent($0.name, value: $0.value) }
                Button("新しい版が出ていないか見る") { check() }
                if isLatest { Label("いちばん新しい版です。", systemImage: "checkmark.circle").foregroundStyle(.secondary) }
                if let update = model.update { UpdateNotice(update: update).listRowInsets(EdgeInsets()) }
            } header: {
                Text("この iPad とアプリ")
            }
            Section {
                let runs = model.device.record.runs.prefix(20)
                if runs.isEmpty { Text("文字起こしか議事録を作ると、ここに速さとメモリが出ます。").foregroundStyle(.secondary) }
                ForEach(runs) { run in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(title(run))（\(run.engine)）")
                        Text(DeviceStore.summary(run)).font(.subheadline).foregroundStyle(.secondary)
                        Text(run.date.formatted(.dateTime.month().day().hour().minute())).font(.footnote).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("速さとメモリ")
            }
        }
        .navigationTitle("うまく動かない時")
    }

    private func check() {
        isLatest = false
        Task {
            do { isLatest = try await !model.checkVersion() } catch { model.report(error) }
        }
    }

    private func title(_ run: DeviceRecord.Run) -> String {
        if run.lessonID == DeviceRecord.Run.trial { return "動くかの試し" }
        if run.lessonID == DeviceRecord.Run.asked { return "頼みごと" }
        guard let lesson = model.lessons.lessons[run.lessonID] else { return run.kind.label }
        return "\(lesson.date.label) \(lesson.subject)の\(run.kind.label)"
    }

    // MARK: 記録

    private var facts: [(name: String, value: String)] {
        [
            ("アプリの版", "\(AppVersion.build)"),
            ("iPad", "\(DeviceStore.model)、iPadOS \(UIDevice.current.systemVersion)"),
            ("メモリ", DeviceStore.size(Int64(ProcessInfo.processInfo.physicalMemory))),
            ("空き容量", DeviceStore.size(Storage.free)),
            ("AI に使える GPU", DeviceStore.hasGPU ? "あります" : "ありません"),
        ]
    }

    private var report: String {
        let settings = model.settings, record = model.device.record
        var lines = facts.map { "\($0.name): \($0.value)" }
        for store in model.models {
            lines.append("モデル \(store.model.name): \(store.state)\(model.isTired(store) ? "、この iPad では使わない" : "")")
        }
        lines.append("使う AI: \(settings.engine.label)、\(model.writer.model.name)")
        lines.append("一度に聞く数: \(record.clips)")
        lines.append("画面を消さないやり方: \(KeepAwake.level)、確かめた長さ: \(WakeTest.confirmed)分")
        lines.append("保存先: \(model.backup.place == nil ? "まだ選んでいない" : "選んである")、\(model.backup.state)")
        lines.append("")
        for run in record.runs {
            lines.append("\(Journal.time(run.date)) \(run.kind.label) \(run.engine) 長さ\(Int(run.length))\(run.isContinued ? " 続きから" : ""): \(DeviceStore.summary(run))")
        }
        return lines.joined(separator: "\n")
    }
}

/// 調べてもらう時に渡すファイル
private struct DeviceReport: Transferable {
    static let name = "授業議事録の動作の記録"

    var head: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { report in
            let file = FileManager.default.temporaryDirectory.appending(path: "\(name).txt")
            try Data("\(report.head)\n\n\(Journal.shared.text)".utf8).write(to: file, options: .atomic)
            return SentTransferredFile(file)
        }
    }
}

/// 触らずに置いても画面が消えないかを、授業の前に試す
private struct WakeSection: View {
    var test: WakeTest

    var body: some View {
        Section {
            switch test.state {
            case .running(let start, let length):
                LabeledContent("試しています") {
                    Text(timerInterval: start...start.addingTimeInterval(length), countsDown: true).monospacedDigit()
                }
                Button("やめる") { test.stop() }
            case .passed(let seconds):
                Label("\(Int(seconds / 60))分、画面は消えませんでした。", systemImage: "checkmark.circle").foregroundStyle(Paper.named("green"))
                start
            case .failed(let seconds):
                Label("\(Int(seconds / 60))分で画面が消えました。\(advice)", systemImage: "exclamationmark.triangle").foregroundStyle(Paper.named("orange"))
                start
            case .stopped:
                Text("途中で終わりました。始めたら、触らずに置いておいてください。").foregroundStyle(.secondary)
                start
            case .idle:
                if WakeTest.confirmed > 0 {
                    Label("\(WakeTest.confirmed)分、消えないことを確かめてあります。", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                }
                start
            }
        } header: {
            Text("画面が消えないかの試験")
        } footer: {
            Text("録音中は、自動ロックの時間が過ぎても画面を消さないようにしています。この iPad で本当に消えないかを、授業の前に試せます。")
        }
    }

    private var start: some View {
        Menu("試す") {
            ForEach([5, 20, 50], id: \.self) { minutes in
                Button("\(minutes)分") { test.start(minutes: minutes) }
            }
        }
    }

    private var advice: String {
        KeepAwake.level < KeepAwake.mostLevel
            ? "消さないためのやり方を増やしたので、もう一度試してください。"
            : "iPad の「設定」の「画面表示と明るさ」で「自動ロック」を「なし」にするか、ボイスメモで録ってください。"
    }
}
