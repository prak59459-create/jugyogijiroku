import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

/// 取り込む録音が、どの授業のものかを確かめる
struct ImportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            LookForm {
                ForEach($model.imports) { ImportRow(recording: $0) }
                if model.isReadingImports {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("音声を読み込んでいます")
                    }
                }
                ForEach(model.importProblems, id: \.self) { Text($0).foregroundStyle(Paper.record) }
            }
            .navigationTitle("録音を取り込む")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("取り込む") {
                        model.saveImports()
                        dismiss()
                    }
                    .disabled(model.isReadingImports || model.imports.isEmpty || model.imports.contains { $0.subject.isEmpty })
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

private struct ImportRow: View {
    @Binding var recording: ImportedRecording
    @Environment(AppModel.self) private var model

    var body: some View {
        LookSection("\(recording.name)（\(Clock.text(recording.seconds))）") {
            DatePicker("始まり", selection: $recording.startedAt)
            Picker("時限", selection: $recording.period) {
                Text("時間外").tag(Int?.none)
                ForEach(model.settings.timetable.periods) { Text("\($0.number)時間目").tag(Int?.some($0.number)) }
            }
            Picker("科目", selection: $recording.subject) {
                Text("選ぶ").tag("")
                ForEach(subjects, id: \.self) { Text($0).tag($0) }
            }
            if model.partner(of: recording) != nil {
                Toggle(isOn: $recording.joins) {
                    Text("この時間の録音と合わせる")
                    Text("2 台で録った時に、よく聞こえる方の声を使います。")
                }
            }
        }
    }

    private var subjects: [String] {
        let known = model.settings.subjects
        return recording.subject.isEmpty || known.contains(recording.subject) ? known : known + [recording.subject]
    }
}
