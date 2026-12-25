import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    /// 最初の案内を見た
    @AppStorage("welcomed") private var isWelcomed = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            PagesView()
            if model.recorder.isActive { RecordingBar() } else if let slot = model.bell.asking { BellBar(slot: slot) }
        }
        .fullScreenCover(isPresented: $model.showsRecorder) { RecordingView() }
        .sheet(isPresented: $model.showsWelcome) { WelcomeView().presentationSizing(.page) }
        .overlay { if model.settings.showsOpening, LookOpening.isReady { LookOpening() } }
        .overlay { if model.lock.isLocked { LockCover(lock: model.lock) } }
        .onAppear {
            // 前のデータがある時は、使い方を知っている
            if !isWelcomed, model.entries.isEmpty { model.showsWelcome = true }
            isWelcomed = true
        }
        .alert("できませんでした", isPresented: Binding(get: { model.trouble != nil }, set: { if !$0 { model.trouble = nil } }), presenting: model.trouble) { trouble in
            if let step = trouble.step, step != .again { Button(step.label) { model.take(step) } }
            Button("閉じる", role: .cancel) {}
        } message: {
            Text($0.message)
        }
        .wearsLook()
    }
}
