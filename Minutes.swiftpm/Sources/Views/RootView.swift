import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.screen) {
            Tab("今日", systemImage: "calendar", value: AppModel.Screen.today) { TodayView() }
            Tab("議事録", systemImage: "book", value: AppModel.Screen.minutes) { MinutesListView() }
            Tab("宿題", systemImage: "checklist", value: AppModel.Screen.homework) { HomeworkView() }
            Tab("設定", systemImage: "gearshape", value: AppModel.Screen.settings) { SettingsView() }
        }
        .safeAreaInset(edge: .bottom) {
            if model.recorder.isActive { RecordingBar() }
        }
        .fullScreenCover(isPresented: $model.showsRecorder) { RecordingView() }
        .alert("できませんでした", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.problem ?? "")
        }
    }
}
