import Foundation
import SwiftUI

extension Look {
    /// 本文の字体。デザインの字体をまだ受け取っていない時と、本文に向かない字体の時は、iPad の字体。
    public func reading(_ style: Font.TextStyle = .body) -> Font {
        _ = fontCount
        guard writesText, let scale = design.readingScale, Look.has(design.fontName) else { return Font.system(style, design: design.plainDesign) }
        return Font.custom(design.fontName, size: Look.points(style) * scale, relativeTo: style)
    }

    /// iPad の設定の文字の大きさが、ふつうの時の大きさ
    private static func points(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline: 18
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }

    /// 議事録の太字を、デザインごとのやり方で目立たせる。太い字のない字体では、太字にしても見た目が変わらない。
    public func emphasize(_ text: inout AttributedString) {
        let ranges: [Range<AttributedString.Index>] = text.runs.filter { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }.map(\.range)
        for range in ranges {
            switch design {
            case .note: text[range][AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = Paper.named("hlY")
            case .ink: text[range][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = Paper.record
            case .board, .stars, .tape, .station: text[range][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = Paper.accent
            }
        }
    }
}

extension Font {
    /// デザインの字体の、本文
    @MainActor public static func look(_ style: Font.TextStyle) -> Font { Look.shared.reading(style) }
}

extension Design {
    /// 箇条書きの点
    public var bullet: String {
        switch self {
        case .note, .board: "・"
        case .station: "■"
        case .stars: "✦"
        case .tape: "▸"
        case .ink: "●"
        }
    }

    /// 本文にも使う字体なら、その大きさの割合。太すぎて本文に向かなければ nil。
    fileprivate var readingScale: CGFloat? {
        switch self {
        case .note: 1.05
        case .board: 1.03
        case .stars: 1.02
        case .ink: 1.08
        case .station, .tape: nil
        }
    }

    /// iPad の字体を使う時の形
    var plainDesign: Font.Design {
        switch self {
        case .tape: .rounded
        case .stars, .ink: .serif
        case .note, .board, .station: .default
        }
    }
}
