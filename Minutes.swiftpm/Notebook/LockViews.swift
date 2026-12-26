import MinutesLook
import MinutesModel
import SwiftUI

/// 鍵のかかった授業
struct LockedLesson: View {
    let id: String
    @Environment(AppModel.self) private var model

    var body: some View {
        LookEmpty("この授業には鍵がかかっています", systemImage: "lock.fill", description: Text("Touch ID かパスコードで開きます。")) {
            Button("開く") { Task { await model.lock.open(id) } }.buttonStyle(.lookMain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onBackdrop()
        .navigationTitle("鍵のかかった授業")
        .navigationBarTitleDisplayMode(.inline)
    }
}
