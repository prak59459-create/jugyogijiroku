import SwiftUI

/// 部品を置く所。黒板に貼った紙の上では、字と絵を濃い色にする。
enum LookSurface {
    case page, paper
}

private struct SurfaceKey: EnvironmentKey {
    static let defaultValue = LookSurface.page
}

extension EnvironmentValues {
    var lookSurface: LookSurface {
        get { self[SurfaceKey.self] }
        set { self[SurfaceKey.self] = newValue }
    }
}

/// 小さな絵。デザインに手描きの絵があればそれを、なければ SF Symbols を使う。名前は SF Symbols のもの。
/// 大きさは、まわりの字に合わせて変わる。
public struct LookIcon: View {
    var name: String
    /// 1 色で描く時の色。決めなければ、絵の色のまま。
    var color: Color?
    @Environment(\.lookSurface) private var surface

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
        if let color {
            color.mask { ArtImage(art) }
        } else if surface == .paper {
            Color(red: 0.16, green: 0.18, blue: 0.19).mask { ArtImage(art) }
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
        "arrow.down.circle": "tray", "clock.arrow.circlepath": "clock",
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
