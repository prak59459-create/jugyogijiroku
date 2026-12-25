import Foundation

/// アプリの着せかえ。設定で選ぶ。
public enum Design: String, CaseIterable, Codable, Sendable, Identifiable {
    case note, board, station, stars, tape, ink

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .note: "ノート"
        case .board: "黒板"
        case .station: "駅"
        case .stars: "星図"
        case .tape: "カセット"
        case .ink: "墨"
        }
    }

    /// 選ぶ画面に出す、ひとこと
    public var phrase: String {
        switch self {
        case .note: "万年筆と、紙の手ざわり"
        case .board: "放課後の、消しのこした黒板"
        case .station: "授業は駅、1 日は 1 本の路線"
        case .stars: "今日の空を、授業がめぐる"
        case .tape: "ボタンを押しこむ、あの感じ"
        case .ink: "和紙と筆と、朱の印"
        }
    }

    /// 見出しの字体のファイル
    var fontFile: String { "font-\(rawValue).ttf" }

    /// 見出しの字体の名前
    var fontName: String {
        switch self {
        case .note: "KleeOne-SemiBold"
        case .board: "YuseiMagic-Regular"
        case .station: "ZenKakuGothicNew-Black"
        case .stars: "ZenAntique-Regular"
        case .tape: "DelaGothicOne-Regular"
        case .ink: "YujiSyuku-Regular"
        }
    }

    /// 小さい字に使う字体。見出しの字体が太すぎて、小さくするとつぶれるデザインだけにある。
    var smallFontName: String? { self == .tape ? "MochiyPopOne-Regular" : nil }
}

/// 昼の色で見るか、夜の色で見るか
public enum Tone: String, CaseIterable, Codable, Sendable, Identifiable {
    /// iPad の設定に合わせる
    case auto
    case day, night

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .auto: "iPad に合わせる"
        case .day: "昼"
        case .night: "夜"
        }
    }
}
