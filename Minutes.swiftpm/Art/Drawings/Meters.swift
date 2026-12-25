import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: 針のメーター

/// 針のふれるメーター。針の動きは、本物の VU メーターと同じばねで計算する。
public struct NeedleMeter: View {
    public enum Kind {
        /// ふつうの大きさ。0.3 秒で針が届く。
        case average
        /// いちばん大きい所。すぐ上がり、ゆっくり下がる。
        case peak
    }

    var kind: Kind
    var level: Double
    var isRunning: Bool

    public init(kind: Kind, level: Double, isRunning: Bool) {
        self.kind = kind
        self.level = level
        self.isRunning = isRunning
    }

    public var body: some View {
        GeometryReader { place in
            let zoom = place.size.width / 240, isHot = isRunning && level > 0.92, name: String = kind == .average ? "VU" : "PEAK"
            ZStack {
                ArtImage("vu.face")
                Text(name).font(Look.shared.wide(13 * zoom)).kerning(1.2 * zoom).foregroundStyle(Paper.named("dialInk"))
                    .position(x: 120 * zoom, y: 86 * zoom)
                if kind == .peak { lamp(isHot).frame(width: 9 * zoom, height: 9 * zoom).position(x: 216 * zoom, y: 56 * zoom) }
                needle.frame(width: 240 * zoom, height: 132 * zoom)
                ArtImage("vu.cover")
            }
            .clipShape(.rect(cornerRadius: 9 * zoom))
        }
        .aspectRatio(240 / 132, contentMode: .fit)
        .dynamicTypeSize(.large)
    }

    /// 音が大きすぎて、割れそうな時にともる
    private func lamp(_ isHot: Bool) -> some View {
        let light: Color = Paper.named("record")
        return Circle().fill(isHot ? light : Paper.named("dialInk").opacity(0.3)).shadow(color: light.opacity(isHot ? 1 : 0), radius: 5)
            .animation(.easeOut(duration: isHot ? 0.05 : 0.7), value: isHot)
    }

    @ViewBuilder private var needle: some View {
        #if canImport(UIKit)
        if Look.shared.moves { LiveNeedle(kind: kind, level: isRunning ? level : 0, palette: Look.shared.palette) } else { still }
        #else
        still
        #endif
    }

    private var still: some View {
        ArtImage("vu.needle").rotationEffect(.radians(NeedleMeter.angle(isRunning ? NeedleMeter.swing(level) : 0)), anchor: UnitPoint(x: 0.5, y: 150 / 132))
    }

    /// 声の大きさ（-50dB が 0、0dB が 1）の時に、針がふれる割合。-25dB で「0」を指す。
    static func swing(_ level: Double) -> Double { level <= 0 ? 0 : min(pow(10, (level - 0.5) * 50 / 20) * 0.7079, 1) }

    /// 割合を、真上からの角度にする
    static func angle(_ swing: Double) -> Double { (-48 + 96 * swing) * .pi / 180 }
}

#if canImport(UIKit)
private struct LiveNeedle: UIViewRepresentable {
    var kind: NeedleMeter.Kind
    var level: Double
    var palette: Palette

    func makeUIView(context: Context) -> NeedleHost { NeedleHost(kind) }

    func updateUIView(_ host: NeedleHost, context: Context) {
        host.wear(palette)
        host.level = level
    }
}

/// 0.1 秒ごとに、次の 0.1 秒の針の動きを計算して渡す。動かすのは Core Animation なので、電池をほとんど使わない。
private final class NeedleHost: UIView {
    var level = 0.0 { didSet { if running == nil { run() } } }
    private let kind: NeedleMeter.Kind
    private let needle = CALayer()
    private var tone: Bool?
    private var running: Task<Void, Never>?
    /// 今のふれの割合と、その速さ
    private var swing = 0.0
    private var speed = 0.0
    /// いちばん大きい所のメーターで、ゆっくり下がっていく目標
    private var held = 0.0
    private static let tick = 0.1

    init(_ kind: NeedleMeter.Kind) {
        self.kind = kind
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        needle.anchorPoint = CGPoint(x: 0.5, y: 150.0 / 132)
        needle.allowsEdgeAntialiasing = true
        layer.addSublayer(needle)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func wear(_ palette: Palette) {
        guard palette.isNight != tone else { return }
        tone = palette.isNight
        needle.contents = ArtShelf.image("vu.needle", palette, scale: 3)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        needle.bounds = bounds
        needle.position = CGPoint(x: bounds.midX, y: bounds.height * 150 / 132)
        needle.transform = CATransform3DMakeRotation(NeedleMeter.angle(swing), 0, 0, 1)
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            running?.cancel()
            running = nil
        } else {
            run()
        }
    }

    /// 音がなくなって針が止まったら、計算も止める
    private func run() {
        guard running == nil, window != nil else { return }
        running = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.advance() else { break }
                try? await Task.sleep(for: .seconds(NeedleHost.tick))
            }
            if !Task.isCancelled { self?.running = nil }
        }
    }

    /// まだ動いていれば true
    private func advance() -> Bool {
        let wanted = NeedleMeter.swing(level)
        held = max(wanted, held - 0.045)
        let goal = kind == .peak ? held : wanted, stiff = kind == .peak ? 900.0 : 320.0, damping = kind == .peak ? 52.0 : 29.0
        guard level > 0 || held > 0 || abs(swing) > 0.002 || abs(speed) > 0.01 else { return false }
        let steps = 6, parts = 4, step = NeedleHost.tick / Double(steps * parts)
        var angles = [NeedleMeter.angle(swing)]
        for _ in 0..<steps {
            for _ in 0..<parts {
                speed += ((goal - swing) * stiff - speed * damping) * step
                swing += speed * step
                // 両はしの針止めで、少しはね返る
                if swing < 0 || swing > 1.02 {
                    swing = min(max(swing, 0), 1.02)
                    speed *= -0.25
                }
            }
            angles.append(NeedleMeter.angle(swing))
        }
        let move = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        move.values = angles
        // 次の計算が少し遅れても、止まって見えないようにする
        move.duration = NeedleHost.tick * 1.1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        needle.transform = CATransform3DMakeRotation(angles[steps], 0, 0, 1)
        needle.add(move, forKey: "swing")
        CATransaction.commit()
        return true
    }

    deinit { running?.cancel() }
}
#endif

// MARK: カウンター

private struct CounterDrumKey: EnvironmentKey {
    static let defaultValue = CGSize(width: 40, height: 62)
}

extension EnvironmentValues {
    /// カウンターの、数字の輪 1 つの大きさ
    public var counterDrum: CGSize {
        get { self[CounterDrumKey.self] }
        set { self[CounterDrumKey.self] = newValue }
    }
}

/// 数字の輪が回って、くり上がる時計
public struct TapeCounter: View {
    var text: String
    @Environment(\.counterDrum) private var drum

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(text.enumerated()), id: \.offset) { item in
                if item.element == Character(":") { colon } else { CounterDrum(name: "digit.\(item.element)", size: drum) }
            }
        }
    }

    private var colon: some View {
        let dot = drum.width * 0.13
        return VStack(spacing: dot * 1.6) {
            Circle().frame(width: dot, height: dot)
            Circle().frame(width: dot, height: dot)
        }
        .foregroundStyle(Paper.named("dial"))
        .padding(.horizontal, 1.5)
    }
}

private struct CounterDrum: View {
    /// 数字の絵の名前
    var name: String
    var size: CGSize

    var body: some View {
        let dark: Color = Paper.named("deckDark"), light: Color = Paper.named("deckLight")
        ZStack {
            LinearGradient(stops: [.init(color: dark, location: 0), .init(color: light, location: 0.45), .init(color: light, location: 0.6), .init(color: dark, location: 1)], startPoint: .top, endPoint: .bottom)
            Paper.named("onLabel").mask { ArtImage(stencil: name) }
                .padding(.horizontal, size.width * 0.1).padding(.vertical, size.height * 0.08)
                .id(name)
                .transition(.push(from: .bottom))
        }
        .frame(width: size.width, height: size.height)
        .overlay { shade }
        .clipShape(.rect(cornerRadius: 3.5))
        .overlay { RoundedRectangle(cornerRadius: 3.5).strokeBorder(Color.black.opacity(0.6), lineWidth: 1) }
        .animation(Look.shared.moves ? .snappy(duration: 0.3) : nil, value: name)
    }

    /// 輪の丸みで、上と下が暗くなる
    private var shade: some View {
        LinearGradient(stops: [.init(color: .black.opacity(0.75), location: 0), .init(color: .black.opacity(0), location: 0.26), .init(color: .black.opacity(0), location: 0.76), .init(color: .black.opacity(0.75), location: 1)], startPoint: .top, endPoint: .bottom)
    }
}

// MARK: 授業の長さのテープ

/// 授業の始まりから終わりまでのテープ。付けた印は、色の付いたつぎ目になる。
public struct TapeCourse: View {
    var progress: Double?
    var points: [LessonPoint]
    /// 授業の長さ（分）
    var minutes: Int

    public init(progress: Double? = nil, points: [LessonPoint], minutes: Int) {
        self.progress = progress
        self.points = points
        self.minutes = minutes
    }

    public var body: some View {
        GeometryReader { place in
            let left: CGFloat = 22, width = max(place.size.width - 44, 1), y: CGFloat = 15
            ZStack(alignment: .topLeading) {
                ribbon.frame(width: width + 8, height: 15).position(x: left + width / 2, y: y)
                if let progress {
                    LinearGradient(colors: [Paper.named("stripeA"), Paper.named("stripeB")], startPoint: .leading, endPoint: .trailing)
                        .frame(width: max(width * progress, 0.1), height: 3).position(x: left + width * progress / 2, y: y + 9.5)
                }
                ForEach(points) { point in splice(point).position(x: left + width * point.place, y: y) }
                roller.position(x: 11, y: y)
                roller.position(x: place.size.width - 11, y: y)
                if let progress { head.position(x: left + width * progress, y: y) }
                scale(width).offset(x: left, y: 28)
            }
            .animation(Look.shared.moves ? .spring(duration: 0.5, bounce: 0.35) : nil, value: points)
        }
        .frame(height: 44)
        .dynamicTypeSize(.large)
        .accessibilityHidden(true)
    }

    private var ribbon: some View {
        let light: Color = Paper.named("tapeA"), dark: Color = Paper.named("tapeB")
        return LinearGradient(stops: [.init(color: light, location: 0), .init(color: dark, location: 0.2), .init(color: dark, location: 0.7), .init(color: light, location: 1)], startPoint: .top, endPoint: .bottom)
    }

    private var roller: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Paper.named("steelLight"), Paper.named("steel"), Paper.named("steelDark")], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(Paper.named("hole")).frame(width: 7, height: 7)
        }
        .frame(width: 22, height: 22)
        .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
    }

    /// 印のつぎ目。上から降りてきて、貼り付く。
    private func splice(_ point: LessonPoint) -> some View {
        RoundedRectangle(cornerRadius: 1.5).fill(Paper.named(point.name))
            .overlay { RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.white.opacity(0.5), lineWidth: 1) }
            .frame(width: 10, height: 21)
            .shadow(color: Paper.named(point.name).opacity(0.7), radius: 3)
            .transition(.offset(y: -26).combined(with: .opacity))
    }

    /// 今の所を示す、録音のヘッド
    private var head: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2).fill(Paper.named("lampOn")).frame(width: 3, height: 27)
            Pointer().fill(Paper.named("lampOn")).frame(width: 13, height: 8).offset(y: -15)
        }
        .shadow(color: Paper.named("stripeB").opacity(0.9), radius: 4)
    }

    private func scale(_ width: CGFloat) -> some View {
        let light: Color = Paper.named("dial")
        return ZStack(alignment: .topLeading) {
            ForEach(0..<6, id: \.self) { index in
                Text("\(minutes * index / 5)").font(Look.shared.wide(9.5)).foregroundStyle(light.opacity(0.75)).fixedSize()
                    .position(x: width * CGFloat(index) / 5, y: 9)
            }
        }
        .frame(width: width, height: 16)
    }
}

private struct Pointer: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
