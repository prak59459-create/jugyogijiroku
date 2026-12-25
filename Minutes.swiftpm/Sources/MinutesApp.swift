import MinutesCore
import MinutesEngine
import MinutesModel
import MinutesNotebook
import SwiftUI

@main
struct MinutesApp: App {
    @State private var model = Result { try AppModel() }
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            switch model {
            case .success(let model):
                RootView().environment(model)
            case .failure(let error):
                ContentUnavailableView("データを開けません", systemImage: "exclamationmark.triangle", description: Text(error.localizedDescription))
            }
        }
        .onChange(of: phase, initial: true) { _, phase in
            if case .success(let model) = model { model.phaseChanged(phase) }
        }
        .commands { LessonCommands(model: try? model.get()) }
    }
}
