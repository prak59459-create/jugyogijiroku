import SwiftUI

/// アプリに鍵がかかっている時に、全部を隠す画面
struct LockCover: View {
    var lock: AppLock

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "lock.fill").font(.largeTitle).imageScale(.large).foregroundStyle(.secondary).accessibilityHidden(true)
            Text("授業議事録に鍵がかかっています").font(.title2.bold())
            Button("開く", systemImage: "touchid") { Task { await lock.unlock() } }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .foregroundStyle(Paper.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paper.page)
    }
}

/// 鍵のかかった授業
struct LockedLesson: View {
    let id: String
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("この授業には鍵がかかっています", systemImage: "lock.fill")
        } description: {
            Text("Touch ID かパスコードで開きます。")
        } actions: {
            Button("開く") { Task { await model.lock.open(id) } }.buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paper.page)
        .navigationTitle("鍵のかかった授業")
        .navigationBarTitleDisplayMode(.inline)
    }
}
