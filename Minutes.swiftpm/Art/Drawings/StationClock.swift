import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// ホームの丸い時計。秒針は 1 周を少し早く回り、上で止まって、分針が進むのを待つ。
public struct StationClock: View {
    /// 0 時からの分。動かしている時は、iPad の時計を使う。
    var minutes: Int

    public init(minutes: Int) {
        self.minutes = minutes
    }

    public var body: some View {
        #if canImport(UIKit)
        if Look.shared.moves {
            LiveClock(palette: Look.shared.palette).aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
        } else {
            still
        }
        #else
        still
        #endif
    }

    private var still: some View {
        ZStack {
            ArtImage("clock.face")
            ArtImage("clock.hour").rotationEffect(.degrees(Double(minutes % 720) / 2))
            ArtImage("clock.minute").rotationEffect(.degrees(Double(minutes % 60) * 6))
            ArtImage("clock.glass")
        }
        .shadow(color: .black.opacity(0.28), radius: 5, y: 3)
        .accessibilityHidden(true)
    }
}

#if canImport(UIKit)
private struct LiveClock: UIViewRepresentable {
    var palette: Palette

    func makeUIView(context: Context) -> ClockHost { ClockHost() }
    func updateUIView(_ host: ClockHost, context: Context) { host.wear(palette) }
}

/// 文字盤と針の layer。針は、画面を描く側のプログラムが回すので、アプリは 1 分に 1 度しか起きない。
private final class ClockHost: UIView {
    private let face = CALayer(), hour = CALayer(), minute = CALayer(), second = CALayer(), glass = CALayer()
    private var key = ""
    private var waiting: Task<Void, Never>?
    /// 秒針が 1 周する秒数。残りの時間は、上で待つ。
    private static let lap = 58.2

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for part in [face, hour, minute, second, glass] { layer.addSublayer(part) }
        for part in [face, hour, minute, second] {
            part.shadowColor = UIColor.black.cgColor
            part.shadowOpacity = 0.26
            part.shadowRadius = 1.6
            part.shadowOffset = CGSize(width: 0, height: 1.8)
        }
        face.shadowRadius = 5
        face.shadowOffset = CGSize(width: 0, height: 3)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func wear(_ palette: Palette) {
        let key = "\(palette.isNight)"
        guard key != self.key else { return }
        self.key = key
        for (part, name) in [(face, "face"), (hour, "hour"), (minute, "minute"), (second, "second"), (glass, "glass")] {
            part.contents = ArtShelf.image("clock." + name, palette, scale: 2.5)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for part in [face, hour, minute, second, glass] {
            part.bounds = bounds
            part.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        waiting?.cancel()
        waiting = nil
        guard window != nil else { return }
        waiting = Task { [weak self] in
            var isFirst = true
            while !Task.isCancelled {
                self?.show(Date(), jumps: !isFirst)
                isFirst = false
                let now = Date().timeIntervalSinceReferenceDate
                try? await Task.sleep(for: .seconds(60.01 - now.truncatingRemainder(dividingBy: 60)))
            }
        }
    }

    /// 分針を合わせ、秒針を、次に上に来るまで回す
    private func show(_ date: Date, jumps: Bool) {
        let parts = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let minutes = Double(parts.minute ?? 0), seconds = Double(parts.second ?? 0) + Double(parts.nanosecond ?? 0) / 1_000_000_000
        let turn = Double.pi * 2, long = minutes / 60 * turn, short = (Double((parts.hour ?? 0) % 12) + minutes / 60) / 12 * turn
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hour.setAffineTransform(CGAffineTransform(rotationAngle: short))
        minute.setAffineTransform(CGAffineTransform(rotationAngle: long))
        second.setAffineTransform(.identity)
        CATransaction.commit()
        if jumps {
            // 分針は、行きすぎてから戻る
            let jump = CAKeyframeAnimation(keyPath: "transform.rotation.z"), step = turn / 60
            jump.values = [long - step, long + step * 0.28, long - step * 0.12, long + step * 0.05, long]
            jump.keyTimes = [0, 0.4, 0.62, 0.82, 1]
            jump.duration = 0.42
            minute.add(jump, forKey: "jump")
        }
        second.removeAnimation(forKey: "sweep")
        guard seconds < ClockHost.lap else { return }
        let sweep = CABasicAnimation(keyPath: "transform.rotation.z")
        sweep.fromValue = seconds / ClockHost.lap * turn
        sweep.toValue = turn
        sweep.duration = ClockHost.lap - seconds
        // 小さな針なので、なめらかに見える中でいちばん少ない回数だけ描く
        sweep.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        second.add(sweep, forKey: "sweep")
    }

    deinit { waiting?.cancel() }
}
#endif
