import MinutesArt
import SwiftUI

/// アプリを開いた時に、ロゴと題字を見せる。その間も、下の画面は触れる。
public struct LookOpening: View {
    @State private var step = Step.playing

    private enum Step {
        case playing, leaving, done
    }

    public init() {}

    public var body: some View {
        if step != .done {
            ZStack {
                Backdrop()
                ArtView("opening").frame(maxWidth: 620).padding(40)
            }
            .ignoresSafeArea()
            .opacity(step == .leaving ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { Look.shared.isOpening = true }
            .onDisappear { Look.shared.isOpening = false }
            .task {
                try? await Task.sleep(for: .seconds(2.7))
                withAnimation(.easeIn(duration: 0.35)) { step = .leaving }
                try? await Task.sleep(for: .seconds(0.4))
                step = .done
                Look.shared.isOpening = false
            }
        }
    }

    /// 動かしてよく、このデザインに絵がある時だけ見せる
    public static var isReady: Bool { Look.shared.moves && ArtBook.has(Look.shared.design.rawValue, "opening") }
}
