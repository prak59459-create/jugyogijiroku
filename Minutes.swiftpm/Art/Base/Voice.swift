import SwiftUI

/// 声の大きさを、左から右へためていく。端まで来たら、初めから書き直す。
@MainActor @Observable
public final class VoiceTrail {
    @ObservationIgnored var level: Double = 0
    public private(set) var samples: [Double] = []
    /// 消えていく途中の、前の波
    public private(set) var past: [Double] = []
    public private(set) var fade: Double = 0

    func add(limit: Int) {
        // 小さい声でも、少しは動いて見えるようにする
        samples.append(0.06 + 0.94 * min(max(level, 0), 1) * Double.random(in: 0.72...1))
        if fade > 0 { fade = max(0, fade - 0.12) }
        if samples.count > limit {
            past = samples
            fade = 1
            samples = []
        }
    }

    /// 動きを止めている時は、形だけを見せる
    func rest() { if samples.isEmpty { samples = (0..<24).map { 0.25 + 0.2 * sin(Double($0)) } } }

    /// 上と下へ順にふれる波。rect の左の端から、step ずつ進む。
    public static func wave(_ samples: [Double], _ rect: CGRect, step: CGFloat) -> Path {
        var path = Path(), x = rect.minX
        path.move(to: CGPoint(x: x, y: rect.midY))
        for (index, sample) in samples.enumerated() {
            let height = rect.height * 0.92 * sample * (index % 2 == 0 ? 1 : -1)
            path.addQuadCurve(to: CGPoint(x: x + step, y: rect.midY), control: CGPoint(x: x + step / 2, y: rect.midY - height))
            x += step
        }
        return path
    }
}

/// 録音している間、声の大きさをためて、中身に渡す。step は波 1 つの幅、spare は右に空ける幅。
public struct VoiceView<Content: View>: View {
    var level: Double
    var isRunning: Bool
    var step: CGFloat
    var spare: CGFloat
    var content: (VoiceTrail, CGSize) -> Content
    @State private var trail = VoiceTrail()

    public init(level: Double, isRunning: Bool, step: CGFloat, spare: CGFloat, @ViewBuilder content: @escaping (VoiceTrail, CGSize) -> Content) {
        self.level = level
        self.isRunning = isRunning
        self.step = step
        self.spare = spare
        self.content = content
    }

    public var body: some View {
        let moves = Look.shared.moves
        GeometryReader { place in
            let limit = max(Int((place.size.width - spare) / step), 4)
            content(trail, place.size)
                .task(id: isRunning && moves) {
                    guard isRunning, moves else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .milliseconds(110))
                        trail.add(limit: limit)
                    }
                }
        }
        .onChange(of: level, initial: true) { trail.level = level }
        .onChange(of: moves, initial: true) { if !moves { trail.rest() } }
    }
}
