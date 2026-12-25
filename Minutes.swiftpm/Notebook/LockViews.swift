import MinutesCore
import MinutesEngine
import MinutesModel
import SwiftUI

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
