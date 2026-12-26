import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

/// 何が容量を使っているかを見せ、使っていないモデルと古い音声を片づけるページ
struct StoragePage: View {
    /// 1 か月分の音声
    private struct Month: Identifiable {
        /// 「2026-12」の形
        var id: String
        var count = 0
        var bytes: Int64 = 0
    }

    @Environment(AppModel.self) private var model
    @State private var months: [Month] = []
    @State private var free: Int64 = 0
    @State private var confirmsModels = false
    @State private var confirmsAudio = false

    var body: some View {
        @Bindable var model = model
        let idle = model.idleModels, old = model.oldAudio
        LookForm {
            Section { LabeledContent("iPad の空き", value: DeviceStore.size(free)) }
            Section {
                let installed = model.models.filter { $0.state == .ready }
                if installed.isEmpty { Text("入っていません").lookFaint() }
                ForEach(installed, id: \.model.name) { store in
                    LabeledContent {
                        Text(DeviceStore.size(store.model.bytes))
                    } label: {
                        Text(store.model.name)
                        if idle.contains(where: { $0 === store }) { Text("いまは使っていません") }
                    }
                }
                if !idle.isEmpty {
                    Button("使っていないモデルを片づける（\(DeviceStore.size(idle.reduce(0) { $0 + $1.model.bytes }))）", role: .destructive) { confirmsModels = true }
                        .confirmationDialog("使っていないモデルを消しますか？", isPresented: $confirmsModels, titleVisibility: .visible) {
                            Button("消す", role: .destructive) {
                                idle.forEach(model.delete)
                                measure()
                            }
                        } message: {
                            Text("設定の「端末内の AI のモデル」から、また入れられます。")
                        }
                }
                NavigationLink("モデルを選ぶ", value: SettingsPage.models)
            } header: {
                LookCaption("端末内の AI のモデル")
            }
            Section {
                Picker("古い音声", selection: $model.settings.audioDays) {
                    Text("消さない").tag(0)
                    ForEach([30, 90, 180, 365], id: \.self) { Text("\($0)日たったら消す").tag($0) }
                }
                if !old.isEmpty {
                    let bytes = old.reduce(Int64(0)) { $0 + Int64(model.lessons.audioSize($1.id)) }
                    Button("\(old.count)件の音声を今すぐ消す（\(DeviceStore.size(bytes))）", role: .destructive) { confirmsAudio = true }
                        .confirmationDialog("\(old.count)件の音声を消しますか？", isPresented: $confirmsAudio, titleVisibility: .visible) {
                            Button("音声を消す", role: .destructive) {
                                model.deleteOldAudio()
                                measure()
                            }
                        } message: {
                            Text("議事録と文字起こしは残ります。")
                        }
                }
            } header: {
                LookCaption("音声")
            } footer: {
                Text("日数を選ぶと、アプリを開いた時に、議事録までできている授業の音声だけを自動で消します。文字起こしと議事録は残ります。消した音声は、保存先の「ゴミ箱」に30日の間残ります。").lookFoot()
            }
            if !months.isEmpty {
                LookSection("月ごとの音声") {
                    ForEach(months) { month in
                        LabeledContent {
                            Text(DeviceStore.size(month.bytes))
                        } label: {
                            Text(month.id.replacing("-", with: "年") + "月")
                            Text("\(month.count)件")
                        }
                    }
                }
            }
        }
        .navigationTitle("容量")
        .task { measure() }
    }

    private func measure() {
        free = Storage.free
        var found: [String: Month] = [:]
        for lesson in model.lessons.lessons.values {
            let bytes = model.lessons.audioSize(lesson.id)
            guard bytes > 0 else { continue }
            let id = String(lesson.date.description.prefix(7))
            found[id, default: Month(id: id)].count += 1
            found[id, default: Month(id: id)].bytes += Int64(bytes)
        }
        months = found.values.sorted { $0.id > $1.id }
    }
}
