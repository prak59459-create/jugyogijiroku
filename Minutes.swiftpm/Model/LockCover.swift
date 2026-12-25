import MinutesLook
import SwiftUI

/// アプリに鍵がかかっている時に、全部を隠す画面
public struct LockCover: View {
    public var lock: AppLock

    public init(lock: AppLock) {
        self.lock = lock
    }

    public var body: some View {
        VStack(spacing: 24) {
            LookPicture("locked", systemImage: "lock.fill")
            LookTitle("授業議事録に鍵がかかっています")
            Button("開く", systemImage: "touchid") { Task { await lock.unlock() } }
                .buttonStyle(.lookMain).controlSize(.large)
        }
        .foregroundStyle(Paper.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onBackdrop()
    }
}
