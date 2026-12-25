import SwiftUI

/// アプリに鍵がかかっている時に、全部を隠す画面
public struct LockCover: View {
    public var lock: AppLock

    public init(lock: AppLock) {
        self.lock = lock
    }

    public var body: some View {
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
