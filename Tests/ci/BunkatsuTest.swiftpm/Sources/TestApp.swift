import SwiftUI
import Moji

@main
struct TestApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 80))
                    .foregroundStyle(.green)
                Text("ビルドできました")
                    .font(.largeTitle.bold())
                Text(Moji.result())
                    .foregroundStyle(.secondary)
            }
        }
    }
}
