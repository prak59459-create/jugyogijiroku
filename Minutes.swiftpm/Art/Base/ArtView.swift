import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 手で描いた絵を動かす。動きを止めている時は、描き終わった形で見せる。
public struct ArtView: View {
    var name: String
    /// 音の大きさなど、外から渡す 0 から 1 の値
    var inputs: [String: Double]
    /// 変わると、初めから動かし直す
    var turn: Int
    /// 今と違うデザインの絵
    var design: Design?
    var isNight: Bool?

    public init(_ name: String, inputs: [String: Double] = [:], turn: Int = 0, of design: Design? = nil, isNight: Bool? = nil) {
        self.name = name
        self.inputs = inputs
        self.turn = turn
        self.design = design
        self.isNight = isNight
    }

    public var body: some View {
        #if canImport(UIKit)
        let look = Look.shared
        let palette = design == nil && isNight == nil ? look.palette : Palette.of(design ?? look.design, isNight: isNight ?? look.isNight)
        if look.moves, let art = ArtShelf.art(name, palette.design) {
            LiveArt(name: name, palette: palette, fontCount: look.fontCount, inputs: inputs, turn: turn)
                .aspectRatio(art.size[0] / art.size[1], contentMode: .fit)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            ArtImage(name, of: design, isNight: isNight)
        }
        #else
        ArtImage(name, of: design, isNight: isNight)
        #endif
    }
}

#if canImport(UIKit)
private struct LiveArt: UIViewRepresentable {
    var name: String
    var palette: Palette
    var fontCount: Int
    var inputs: [String: Double]
    var turn: Int

    func makeUIView(context: Context) -> ArtHost { ArtHost() }

    func updateUIView(_ host: ArtHost, context: Context) {
        let key = "\(palette.design.rawValue) \(palette.isNight) \(name) \(fontCount) \(turn)"
        host.show(name, palette, key: key)
        host.set(inputs)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ArtHost, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: uiView.artSize)
    }
}

/// 絵の layer を、画面の大きさに合わせて載せる
final class ArtHost: UIView {
    private var key = ""
    private var stage: ArtStage?
    private(set) var artSize = CGSize(width: 48, height: 48)

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    func show(_ name: String, _ palette: Palette, key: String) {
        guard key != self.key else { return }
        self.key = key
        stage?.root.removeFromSuperlayer()
        guard let art = ArtShelf.art(name, palette.design) else {
            stage = nil
            return
        }
        artSize = art.bounds.size
        let next = ArtStage(art, supplies: Look.supplies(palette.design, palette))
        stage = next
        layer.addSublayer(next.root)
        setNeedsLayout()
        if window != nil { next.play() }
    }

    func set(_ inputs: [String: Double]) {
        for (name, value) in inputs { stage?.set(name, to: value, over: 0.12) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { stage?.play() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let stage, bounds.width > 0, bounds.height > 0 else { return }
        let zoom = min(bounds.width / artSize.width, bounds.height / artSize.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.root.setAffineTransform(CGAffineTransform(scaleX: zoom, y: zoom))
        stage.root.position = CGPoint(x: (bounds.width - artSize.width * zoom) / 2, y: (bounds.height - artSize.height * zoom) / 2)
        stage.sharpen(max(1, zoom) * traitCollection.displayScale)
        CATransaction.commit()
    }
}
#endif
