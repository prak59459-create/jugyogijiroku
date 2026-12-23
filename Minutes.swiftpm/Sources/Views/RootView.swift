import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.screen) {
            Tab("今日", systemImage: "calendar", value: AppModel.Screen.today) { TodayView() }
            Tab("議事録", systemImage: "book", value: AppModel.Screen.minutes) { MinutesListView() }
            Tab("勉強", systemImage: "graduationcap", value: AppModel.Screen.study) { StudyView() }
            Tab("宿題", systemImage: "checklist", value: AppModel.Screen.homework) { HomeworkView() }
            Tab("設定", systemImage: "gearshape", value: AppModel.Screen.settings) { SettingsView() }
        }
        .safeAreaInset(edge: .bottom) {
            if model.recorder.isActive { RecordingBar() } else if let slot = model.bell.asking { BellBar(slot: slot) }
        }
        .fullScreenCover(isPresented: $model.showsRecorder) { RecordingView() }
        .alert("できませんでした", isPresented: Binding(get: { model.trouble != nil }, set: { if !$0 { model.trouble = nil } }), presenting: model.trouble) { trouble in
            if let step = trouble.step, step != .again { Button(step.label) { model.take(step) } }
            Button("閉じる", role: .cancel) {}
        } message: {
            Text($0.message)
        }
    }
}
