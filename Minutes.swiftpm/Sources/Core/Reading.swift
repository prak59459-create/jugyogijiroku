import CoreFoundation
import Foundation

/// 文の読み。iPadOS に入っている日本語の辞書で、漢字も読む。
enum Reading {
    private static let language: String = "ja"
    private static var japanese: CFLocale? { CFLocaleCreate(kCFAllocatorDefault, CFLocaleIdentifier(rawValue: language as CFString)) }

    /// ローマ字の読み。空白と記号は除く。
    static func romaji(_ text: String) -> String {
        let string = text as CFString, length = CFStringGetLength(string)
        guard length > 0, let locale = japanese else { return "" }
        let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, string, CFRangeMake(0, length), kCFStringTokenizerUnitWord, locale)
        var result = ""
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            guard let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String else { continue }
            result += latin
        }
        return plain(result)
    }

    /// かなをローマ字にする
    static func romaji(kana: String) -> String {
        let text = NSMutableString(string: kana)
        CFStringTransform(text as CFMutableString, nil, kCFStringTransformLatinHiragana, true)
        CFStringTransform(text as CFMutableString, nil, kCFStringTransformLatinKatakana, true)
        return plain(text as String)
    }

    /// ひらがなの読み。ふりがなに使う。
    static func hiragana(_ text: String) -> String {
        let text = NSMutableString(string: romajiWithSpaces(text))
        CFStringTransform(text as CFMutableString, nil, kCFStringTransformLatinHiragana, false)
        return (text as String).replacingOccurrences(of: " ", with: "")
    }

    private static func romajiWithSpaces(_ text: String) -> String {
        let string = text as CFString, length = CFStringGetLength(string)
        guard length > 0, let locale = japanese else { return "" }
        let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, string, CFRangeMake(0, length), kCFStringTokenizerUnitWord, locale)
        var parts: [String] = []
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            if let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String { parts.append(latin) }
        }
        return parts.joined(separator: " ")
    }

    /// 小文字の英字だけにし、伸ばす音の書き方の違いをそろえる
    private static func plain(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        return String(folded.unicodeScalars.filter { $0.value >= 0x61 && $0.value <= 0x7A }.map(Character.init))
    }
}
