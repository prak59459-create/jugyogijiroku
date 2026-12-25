import CoreFoundation
import Foundation
import MinutesEngine

/// 文の読み。iPadOS に入っている日本語の辞書で、漢字も読む。
public enum Reading {
    private static let language: String = "ja"
    public static var japanese: CFLocale? { CFLocaleCreate(kCFAllocatorDefault, CFLocaleIdentifier(rawValue: language as CFString)) }

    /// ローマ字の読み。空白と記号は除く。
    public static func romaji(_ text: String) -> String {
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

    /// たくさんの言葉の、ローマ字の読み。1 つずつ読むと、そのたびに辞書の用意がいるので、行に分けてつなげて読む。
    /// 前後に言葉があるので、「光合成」を「ひかりごうせい」と読むような間違いも減る。
    public static func romaji(all words: [String]) -> [String] {
        guard let locale = japanese else { return words.map { _ in "" } }
        var readings: [String] = []
        for start in stride(from: 0, to: words.count, by: 500) {
            let part = words[start..<min(start + 500, words.count)].map { $0.replacingOccurrences(of: "\n", with: " ") }
            /// それぞれの言葉の、次の言葉の始まり
            var ends: [Int] = [], length = 0
            for word in part {
                length += word.utf16.count + 1
                ends.append(length)
            }
            let string = part.joined(separator: "\n") as CFString
            let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, string, CFRangeMake(0, CFStringGetLength(string)), kCFStringTokenizerUnitWord, locale)
            var found = part.map { _ in "" }, index = 0
            while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
                let place = CFStringTokenizerGetCurrentTokenRange(tokenizer).location
                while index < ends.count - 1, place >= ends[index] { index += 1 }
                guard let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String else { continue }
                found[index] += latin
            }
            readings += found.map(plain)
        }
        return readings
    }

    /// かなをローマ字にする
    public static func romaji(kana: String) -> String {
        let text = NSMutableString(string: kana)
        CFStringTransform(text as CFMutableString, nil, kCFStringTransformLatinHiragana, true)
        CFStringTransform(text as CFMutableString, nil, kCFStringTransformLatinKatakana, true)
        return plain(text as String)
    }

    /// ひらがなの読み。ふりがなに使う。
    public static func hiragana(_ text: String) -> String { hiragana(latin: romajiWithSpaces(text)) }

    /// 「shōnen」などのローマ字を、「しょうねん」にする
    public static func hiragana(latin: String) -> String {
        var plain = ""
        for scalar in latin.decomposedStringWithCanonicalMapping.unicodeScalars {
            // 伸ばす音の印（ō や ô）
            if scalar.value == 0x0304 || scalar.value == 0x0302 {
                plain += plain.hasSuffix("o") ? "u" : String(plain.suffix(1))
            } else {
                plain.unicodeScalars.append(scalar)
            }
        }
        let text = NSMutableString(string: plain)
        CFStringTransform(text as CFMutableString, nil, kCFStringTransformLatinHiragana, false)
        return (text as String).replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "'", with: "")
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
        return String(decoding: folded.utf8.filter { $0 >= 0x61 && $0 <= 0x7A }, as: UTF8.self)
    }
}
