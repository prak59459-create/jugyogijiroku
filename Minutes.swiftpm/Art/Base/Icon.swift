import SwiftUI

/// 部品を置く所。黒板に貼った紙の上では、字と絵を濃い色にする。sticky は、色の付いた紙。plate は、昼でも濃い色の看板。
public enum LookSurface: Sendable {
    case page, paper, sticky, plate
}

private struct SurfaceKey: EnvironmentKey {
    static let defaultValue = LookSurface.page
}

private struct IconColorKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    public var lookSurface: LookSurface {
        get { self[SurfaceKey.self] }
        set { self[SurfaceKey.self] = newValue }
    }

    /// 塗りつぶしたボタンの上などで、絵を 1 色で描く時の色
    public var lookIconColor: Color? {
        get { self[IconColorKey.self] }
        set { self[IconColorKey.self] = newValue }
    }
}

extension View {
    /// 目立たせない字の色にする
    public func lookFaint() -> some View { modifier(FaintStyle()) }
}

/// iPadOS の .secondary は、紙の色の上では薄すぎて読みにくいので、デザインの色を使う
private struct FaintStyle: ViewModifier {
    @Environment(\.lookSurface) private var surface

    func body(content: Content) -> some View { content.foregroundStyle(color) }

    private var color: Color {
        switch surface {
        case .page: Paper.faint
        case .paper: Color(red: 0.36, green: 0.37, blue: 0.40)
        case .sticky: Paper.ink.opacity(0.82)
        case .plate: Paper.named("plateFaint")
        }
    }
}

/// 小さな絵。デザインに手描きの絵があればそれを、なければ SF Symbols を使う。名前は SF Symbols のもの。
/// 大きさは、まわりの字に合わせて変わる。
public struct LookIcon: View {
    var name: String
    /// 1 色で描く時の色。決めなければ、絵の色のまま。
    var color: Color?
    @Environment(\.lookSurface) private var surface
    @Environment(\.lookIconColor) private var ownColor

    public init(_ name: String, color: Color? = nil) {
        self.name = name
        self.color = color
    }

    public var body: some View {
        if let art = LookIcon.art(name) {
            // 字の大きさに合わせるために、見えない SF Symbols の上に重ねる
            Image(systemName: "square").hidden().overlay { picture(art).scaleEffect(1.38) }.accessibilityHidden(true)
        } else {
            Image(systemName: name).accessibilityHidden(true)
        }
    }

    @ViewBuilder private func picture(_ art: String) -> some View {
        if let color = color ?? ownColor {
            color.mask { ArtImage(stencil: art) }
        } else if surface == .paper {
            Color(red: 0.16, green: 0.18, blue: 0.19).mask { ArtImage(stencil: art) }
        } else if surface == .plate {
            Paper.named("onPlate").mask { ArtImage(stencil: art) }
        } else {
            ArtImage(art)
        }
    }

    /// 今のデザインにある絵の名前
    static func art(_ name: String) -> String? {
        let design = Look.shared.design, own = "icon." + (LookIcon.same[name] ?? name)
        return ArtBook.has(design.rawValue, own) ? own : nil
    }

    /// 違う名前でも、同じ絵でよいもの
    private static let same: [String: String] = [
        "calendar": "today", "book": "minutes", "graduationcap": "study", "checklist": "homework", "gearshape": "settings",
        "star.fill": "important", "text.badge.checkmark": "exam", "doc.badge.clock": "exam", "questionmark": "unclear",
        "mic": "mic.fill", "record.circle": "mic.fill", "bell.fill": "bell", "calendar.badge.checkmark": "calendar.check",
        "exclamationmark.triangle.fill": "exclamationmark.triangle", "square.and.arrow.down": "tray", "tray.and.arrow.down": "tray",
        "arrow.down.circle": "tray", "clock.arrow.circlepath": "clock", "clock.badge": "clock", "play": "play.fill", "flame": "flame.fill",
        "text.magnifyingglass": "magnifyingglass", "wand.and.sparkles": "sparkles", "checkmark": "checkmark.circle", "checkmark.circle.fill": "checkmark.circle",
        "doc.on.doc": "doc.text", "doc.badge.plus": "doc.text", "doc.richtext": "doc.text", "doc.on.clipboard": "doc.text", "note.text.badge.plus": "doc.text",
        "tablecells": "list.bullet.rectangle", "globe": "globe.asia.australia", "shippingbox": "internaldrive", "photo.badge.plus": "photo",
        "calendar.badge.plus": "calendar.badge.clock", "line.3.horizontal.decrease.circle": "line.3.horizontal.decrease", "rectangle.stack.badge.plus": "rectangle.stack",
        "pencil.tip.crop.circle": "pencil.tip", "pencil.tip.crop.circle.fill": "pencil.tip", "ellipsis.circle": "ellipsis", "text.badge.plus": "plus",
        "books.vertical.fill": "books.vertical", "iphone": "ipad", "exclamationmark.circle": "exclamationmark.bubble",
    ]
}

/// 手描きの絵が付いた札。Label と同じ並び。
public struct LookLabel: View {
    var title: String
    var icon: String

    public init(_ title: String, icon: String) {
        self.title = title
        self.icon = icon
    }

    public var body: some View {
        Label { Text(title) } icon: { LookIcon(icon) }
    }
}

/// 画面の上の道具に置く絵。名前は読み上げる。
public struct ToolIcon: View {
    var title: String
    var icon: String

    public init(_ title: String, icon: String) {
        self.title = title
        self.icon = icon
    }

    public var body: some View {
        Label { Text(title) } icon: { picture }.labelStyle(.iconOnly)
    }

    /// 画面の上の道具では、大きさの指定が効かない。画像の元の大きさを、ちょうどよくしておく。
    private var picture: Image {
        guard let art = LookIcon.art(icon), let image = ArtShelf.image(art, Look.shared.palette, scale: 3) else { return Image(systemName: icon) }
        return Image(decorative: image, scale: CGFloat(image.width) / 27).renderingMode(.original)
    }
}

/// 手描きの絵が付いたボタン。Button(_:systemImage:) と同じように使う。メニューと、画面の上の道具には使わない。
public struct IconButton: View {
    var title: String
    var icon: String
    var role: ButtonRole?
    var action: () -> Void

    public init(_ title: String, icon: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.role = role
        self.action = action
    }

    public var body: some View {
        // 絵だけを見せる時も、名前を読み上げる
        Button(role: role, action: action) { LookLabel(title, icon: icon) }.accessibilityLabel(title)
    }
}
