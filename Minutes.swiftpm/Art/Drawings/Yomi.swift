import CoreFoundation
import Foundation

/// 駅名標に書く、科目の名前の読み
public struct Yomi: Equatable, Sendable {
    public var kana: String
    /// 頭が大文字のローマ字。のばす音は「ō」のように書く。
    public var roman: String

    /// 駅番号の、2 文字の記号
    public var code: String {
        let letters = roman.folding(options: .diacriticInsensitive, locale: nil).uppercased().filter { $0.isASCII && $0.isLetter }
        return letters.isEmpty ? "ST" : String(letters.prefix(2))
    }

    @MainActor private static var known: [String: Yomi] = [:]

    @MainActor public static func of(_ name: String) -> Yomi {
        if let yomi = known[name] { return yomi }
        let kana = table[name] ?? spell(name), yomi = Yomi(kana: kana, roman: romanize(kana))
        known[name] = yomi
        return yomi
    }

    /// よくある科目。読みを間違えると目立つので、決めておく。
    private static let table: [String: String] = [
        "国語": "こくご", "現代文": "げんだいぶん", "古典": "こてん", "古文": "こぶん", "漢文": "かんぶん", "書写": "しょしゃ", "書道": "しょどう",
        "数学": "すうがく", "算数": "さんすう", "理科": "りか", "物理": "ぶつり", "化学": "かがく", "生物": "せいぶつ", "地学": "ちがく",
        "社会": "しゃかい", "地理": "ちり", "歴史": "れきし", "公民": "こうみん", "公共": "こうきょう", "日本史": "にほんし", "世界史": "せかいし", "倫理": "りんり", "政治経済": "せいじけいざい",
        "英語": "えいご", "英会話": "えいかいわ", "英文法": "えいぶんぽう", "情報": "じょうほう", "専門": "せんもん", "情報・専門": "じょうほう・せんもん", "技術": "ぎじゅつ", "家庭": "かてい", "家庭科": "かていか", "技術・家庭": "ぎじゅつ・かてい",
        "音楽": "おんがく", "美術": "びじゅつ", "図工": "ずこう", "体育": "たいいく", "保健": "ほけん", "保健体育": "ほけんたいいく", "道徳": "どうとく", "総合": "そうごう", "探究": "たんきゅう", "学活": "がっかつ",
        "放課後": "ほうかご", "おうち": "おうち",
    ]

    /// 表にない名前は、iPad の辞書で読む
    private static func spell(_ name: String) -> String {
        let text = name as NSString, string = name as CFString, locale = CFLocaleCreate(kCFAllocatorDefault, CFLocaleIdentifier(rawValue: "ja" as CFString))
        let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, string, CFRangeMake(0, CFStringGetLength(string)), kCFStringTokenizerUnitWordBoundary, locale)
        var result = ""
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer), word = text.substring(with: NSRange(location: range.location, length: range.length))
            let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
            let isPlain = word.unicodeScalars.allSatisfy { $0.isASCII }
            result += isPlain ? word : latin?.applyingTransform(.latinToHiragana, reverse: false) ?? word
        }
        return result
    }

    private static func romanize(_ kana: String) -> String {
        var text = kana.applyingTransform(.latinToHiragana, reverse: true) ?? kana
        for (from, to) in [("ou", "ō"), ("oo", "ō"), ("uu", "ū"), ("n'", "n"), ("・", "-")] { text = text.replacingOccurrences(of: from, with: to) }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
