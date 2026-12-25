import MinutesCore
import MinutesLook
import MinutesModel
import MinutesNotebook
import SwiftUI

/// 端末内の AI のモデルを入れ、動くかを確かめるページ
struct ModelsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        LookForm {
            Section {
                LocalModelStatus(store: model.transcriber)
                ModelTrial(store: model.transcriber)
                if model.transcriber.state == .ready {
                    Toggle("もう一度聞いて、聞き間違いを減らす", isOn: $model.settings.hearsTwice)
                    Toggle("「えー」「あのー」などを省く", isOn: $model.settings.omitsFillers)
                }
            } header: {
                // モデルの名前は、VoiceOver では 1 文字ずつ読まれて分かりにくい
                LookCaption("文字起こし（\(model.transcriber.model.name)）").accessibilityLabel("文字起こしのモデル")
            } footer: {
                Text("モデルを入れると、授業の後の文字起こしが、iPadOS のものからこのモデルに変わります。音声は iPad の外に出ません。前の授業は、「その他」の「文字起こしをやり直す」で作り直せます。もう一度聞く時は、短く区切って聞き、はっきり聞こえた方の文を使います。時間は2倍近くかかります。").lookFoot()
            }
            Section {
                Picker("モデル", selection: $model.settings.writer) {
                    ForEach(WriterModel.allCases) { Text($0.model.name).tag($0) }
                }
                LocalModelStatus(store: model.writer)
                ModelTrial(store: model.writer)
                if model.settings.writer == .lfm3 { Toggle("考えてから書く", isOn: $model.settings.thinks) }
            } header: {
                LookCaption("議事録")
            } footer: {
                Group {
                    switch model.settings.writer {
                    case .bonsai: Text("いちばん正確に書けるモデルです。その分、時間がかかります。")
                    case .lfm3: Text("軽いモデルです。「考えてから書く」と、時間はかかりますが、聞き間違いや締切の日付に強くなります。")
                    }
                }
                .lookFoot()
            }
            LookSection("キーボードの辞書と、声を見分けるモデル") { PartsStatus(parts: model.parts) }
        }
        .navigationTitle("端末内の AI のモデル")
    }
}

/// アプリを初めて開いた時に受け取るファイル（53 MB）の状態
private struct PartsStatus: View {
    var parts: PartStore

    var body: some View {
        if parts.isFetching {
            HStack(spacing: 10) {
                ProgressView()
                Text("受け取っています")
            }
        } else if AppPart.all.allSatisfy({ parts[$0] != nil }) {
            LookLabel("入っています", icon: "checkmark.circle.fill")
        } else {
            if let problem = parts.problem { Text(problem).foregroundStyle(Paper.record) }
            Button("受け取る（53 MB）") { parts.fetch() }
        }
    }
}

/// 入れる前に、空き容量とメモリと GPU が足りるかを見せる
private struct ModelCheck: View {
    var store: ModelStore
    @Environment(AppModel.self) private var model

    var body: some View {
        if !store.isSuitable {
            LookLabel(advice, icon: "exclamationmark.triangle").foregroundStyle(Paper.named("orange"))
        } else if store.lack > 0 {
            LookLabel("空き容量が、あと \(DeviceStore.size(store.lack)) 足りません。", icon: "exclamationmark.triangle").foregroundStyle(Paper.named("orange"))
            StepButton(step: .storage)
        } else {
            LookLabel("この iPad の空き容量、メモリ、GPU で動く見込みです。", icon: "checkmark.circle").lookFaint()
        }
    }

    private var advice: String {
        let isHeavy = store.model == .bonsai && model.settings.writer == .bonsai
        return "この iPad では、メモリか GPU が足りず、最後まで動かないかもしれません。" + (isHeavy ? "軽いモデルの \(LocalModel.lfm3.name) を選んでください。" : "")
    }
}

/// 入れたモデルが、この iPad で動くかを試した結果
private struct ModelTrial: View {
    var store: ModelStore
    @Environment(AppModel.self) private var model
    @State private var isTrying = false

    var body: some View {
        if store.state == .ready {
            if model.isTired(store) {
                LookLabel("この iPad では最後まで動かなかったので、使っていません。", icon: "exclamationmark.triangle").foregroundStyle(Paper.named("orange"))
                StepButton(step: .forgive)
            } else if let run = model.device.record.trial(of: store.model.name) {
                LookLabel(DeviceStore.summary(run), icon: run.end == .done ? "checkmark.circle" : "exclamationmark.triangle").lookFaint()
            }
            if isTrying {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("短い仕事をさせて、確かめています")
                }
            } else {
                Button("動くか試す") { tryOut() }
            }
        }
    }

    private func tryOut() {
        isTrying = true
        Task {
            do { try await model.processor.tryOut(store) } catch { model.report(error) }
            isTrying = false
        }
    }
}

/// 端末内のモデルの状態と、入れる・消す操作
struct LocalModelStatus: View {
    var store: ModelStore
    @Environment(AppModel.self) private var model
    @State private var confirmsDelete = false

    var body: some View {
        let size = ByteCountFormatStyle(style: .file).format(store.model.bytes)
        switch store.state {
        case .missing:
            ModelCheck(store: store)
            Button("モデルを入れる（\(size)）") { store.install() }
            Link("利用条件", destination: store.model.page)
        case .downloading(let ratio):
            ProgressView(value: ratio) { Text("ダウンロード中 \(Int(ratio * 100))%（アプリを開いたままにしてください）") }
            Button("やめる") { store.cancel() }
        case .verifying:
            HStack(spacing: 10) {
                ProgressView()
                Text("壊れていないか確かめています")
            }
        case .converting(let ratio):
            ProgressView(value: ratio) { Text("使える形に変えています \(Int(ratio * 100))%（アプリを開いたままにしてください）") }
        case .ready:
            HStack {
                LookLabel("入っています", icon: "checkmark.circle.fill")
                Spacer()
                Button("消す", role: .destructive) { confirmsDelete = true }
            }
            .confirmationDialog("モデルを消しますか？", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("消す", role: .destructive) { model.delete(store) }
            } message: {
                Text("文字起こしと議事録は消えません。使う時は、もう一度ダウンロードします。")
            }
        case .failed(let reason):
            Text(reason).foregroundStyle(Paper.record)
            Button("もう一度") { store.install() }
        }
    }
}
