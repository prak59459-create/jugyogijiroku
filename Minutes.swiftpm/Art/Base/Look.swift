import CoreGraphics
import CoreText
import Foundation
import Observation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 今の見た目。どの画面も、色と絵をここから受け取る。デザインを替えると、開いている画面もその場で変わる。
@MainActor @Observable
public final class Look {
    public static let shared = Look()

    public private(set) var design = Design.note
    public private(set) var isNight = false
    /// 今の色
    public private(set) var palette: Palette
    /// 字体を受け取るたびに増える。字を描き直すために見る。
    public private(set) var fontCount = 0

    // MARK: 動き

    /// iPad の設定で、動きを減らしている
    public var reducesMotion = false
    /// 電池を節約している間や、画面を暗くしている間
    public var isResting = false
    /// 設定で、動きを止めている
    public var isStill = false
    /// 本文も、デザインの字体で書く
    public var writesText = true
    /// 開いた時のロゴを見せている間
    public var isOpening = false
    /// 試験で、画面を画像にしている
    @ObservationIgnored public internal(set) var isPicture = false
    /// 絵や画面の切り替えを動かしてよい
    public var moves: Bool { !reducesMotion && !isResting && !isStill }

    init() { palette = Palette.of(.note, isNight: false) }

    /// 見た目を替える。同じなら何もしない。
    public func wear(_ design: Design, isNight: Bool) {
        guard design != self.design || isNight != self.isNight else { return }
        self.design = design
        self.isNight = isNight
        palette = Palette.of(design, isNight: isNight)
        ArtTile.forget()
        ArtShelf.forget()
    }

    /// 紙や PDF にする間だけ、昼のノートの見た目にする。黒板の白い字は、白い紙に刷ると読めない。
    public func printed<Result>(_ work: () throws -> Result) rethrows -> Result {
        let before = (design: design, isNight: isNight, isPicture: isPicture)
        wear(.note, isNight: false)
        isPicture = true
        defer {
            isPicture = before.isPicture
            wear(before.design, isNight: before.isNight)
        }
        return try work()
    }

    /// 今の色が、暗い方か。黒板は、昼でも地の色が濃い。
    public var isDark: Bool { palette.isDark }

    // MARK: 字

    /// 受け取った字体のファイルを使えるようにする
    public func add(font file: URL) {
        guard CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) else { return }
        Look.known = [:]
        fontCount += 1
        ArtShelf.forget()
    }

    /// そのデザインの、見出しの字体。まだ受け取っていなければ、iPad の字体。
    public func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .body, of design: Design? = nil) -> Font {
        _ = fontCount
        let design = design ?? self.design, name: String = Look.name(design, size)
        guard Look.has(name) else { return Font.system(size: size, weight: .bold, design: design.plainDesign == .serif ? .serif : .rounded) }
        return Font.custom(name, size: size, relativeTo: style)
    }

    #if canImport(UIKit)
    /// UIKit の部品に使う、見出しの字体。まだ受け取っていなければ nil。
    public func uiFont(_ size: CGFloat, relativeTo style: UIFont.TextStyle) -> UIFont? {
        UIFont(name: Look.name(design, size), size: size).map { UIFontMetrics(forTextStyle: style).scaledFont(for: $0) }
    }
    #endif

    /// その大きさに使う字体。小さい字のための字体があれば、それを使う。
    private static func name(_ design: Design, _ size: CGFloat) -> String {
        guard size < 26, let small = design.smallFontName, has(small) else { return design.fontName }
        return small
    }

    /// 調べ終わった字体
    private static var known: [String: Bool] = [:]

    public static func has(_ font: String) -> Bool {
        if let answer = known[font] { return answer }
        let answer = CTFontCopyPostScriptName(CTFontCreateWithName(font as CFString, 12, nil)) as String == font
        known[font] = answer
        return answer
    }

    // MARK: 絵の材料

    func supplies() -> ArtSupplies { Look.supplies(design, palette) }

    static func supplies(_ design: Design, _ palette: Palette) -> ArtSupplies {
        ArtSupplies(
            color: { palette.cg($0) },
            tile: { name, tint in Tiles.image(name).flatMap { ArtTile.tinted($0, tint) } },
            font: { name, size in
                let wanted = name.isEmpty ? design.fontName : name
                return has(wanted) ? CTFontCreateWithName(wanted as CFString, size, nil) : CTFontCreateUIFontForLanguage(.emphasizedSystem, size, "ja" as CFString) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
            })
    }
}

/// デザイン 1 つ分の色。昼か夜の片方。
public struct Palette: Sendable {
    @MainActor private static var made: [String: Palette] = [:]

    @MainActor static func of(_ design: Design, isNight: Bool) -> Palette {
        let key = design.rawValue + (isNight ? "/night" : "/day")
        if let palette = made[key] { return palette }
        let palette = Palette(design, isNight: isNight)
        made[key] = palette
        return palette
    }

    let design: Design
    public let isNight: Bool
    private let colors: [String: CGColor]

    init(_ design: Design, isNight: Bool) {
        self.design = design
        self.isNight = isNight
        let names = ArtBook.colors(design.rawValue)[isNight ? "night" : "day"] ?? [:]
        colors = names.mapValues { ArtBook.color(hex: $0) }
    }

    public func cg(_ name: String) -> CGColor {
        if name.hasPrefix("#") { return ArtBook.color(hex: name) }
        return colors[name] ?? CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
    }

    subscript(name: String) -> Color { Color(cgColor: cg(name)) }

    /// 地の色が濃い
    var isDark: Bool { light(of: "page") < 0.22 }

    /// 目に見える明るさ（0 から 1）。字との濃さの差を計るのに使う。
    func light(of name: String) -> Double {
        let parts = (cg(name).components ?? [1, 1, 1]).prefix(3).map { part -> Double in
            let value = Double(part)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        guard parts.count == 3 else { return 1 }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
}

/// 画面に使う色
@MainActor
public enum Paper {
    /// 画面の地
    public static var page: Color { Look.shared.palette["page"] }
    /// 囲みの地
    public static var card: Color { Look.shared.palette["card"] }
    /// 罫線
    public static var rule: Color { Look.shared.palette["rule"] }
    /// ノートの左の縦線
    public static var margin: Color { Look.shared.palette["margin"] }
    public static var ink: Color { Look.shared.palette["ink"] }
    /// 目立たせない字
    public static var faint: Color { Look.shared.palette["faint"] }
    /// 自分で書いた文
    public static var pen: Color { Look.shared.palette["pen"] }
    /// 授業で話されていない補足
    public static var supplement: Color { Look.shared.palette["supplement"] }
    /// 押せる所や、選んだもの
    public static var accent: Color { Look.shared.palette["accent"] }
    /// accent の上に載せる字
    public static var onAccent: Color { Look.shared.palette["onAccent"] }
    /// 録音
    public static var record: Color { Look.shared.palette["record"] }
    /// record の上に載せる字
    public static var onRecord: Color { Look.shared.palette["onRecord"] }

    /// 科目の色など、名前で選ぶ色
    public static func named(_ name: String) -> Color { Look.shared.palette[name] }

    /// その色で塗った上に載せる字。読みやすい方の、白か黒。
    public static func over(_ name: String) -> Color {
        Look.shared.palette.light(of: name) > 0.2 ? Color(red: 0.09, green: 0.11, blue: 0.13) : .white
    }
}
