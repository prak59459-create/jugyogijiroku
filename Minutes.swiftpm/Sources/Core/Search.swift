import Foundation

/// 全文検索。大文字と小文字、全角と半角を区別しない。
/// 濁点は区別する（区別しないと「が」と「か」が同じになる）。
enum Search {
    struct Hit: Equatable {
        /// 見つかった所の前後
        var snippet: String
        /// 文字起こしで見つかった時の時刻
        var time: Double?
    }

    private static let options: String.CompareOptions = [.caseInsensitive, .widthInsensitive]

    /// 空白で区切った語。すべてを含むものだけを見つける。
    static func terms(_ query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func find(_ terms: [String], in minutes: Minutes) -> Hit? {
        let text = [minutes.title, minutes.subject, minutes.body].joined(separator: "\n")
        return containsAll(terms, in: text) ? Hit(snippet: snippet(terms, in: minutes.body)) : nil
    }

    static func find(_ terms: [String], in transcript: Transcript) -> Hit? {
        let text = transcript.utterances.map(\.text).joined(separator: "\n")
        guard containsAll(terms, in: text) else { return nil }
        let place = transcript.utterances.first { range(of: terms, in: $0.text) != nil }
        return Hit(snippet: snippet(terms, in: place?.text ?? text), time: place?.start)
    }

    private static func containsAll(_ terms: [String], in text: String) -> Bool {
        !terms.isEmpty && terms.allSatisfy { text.range(of: $0, options: options) != nil }
    }

    private static func range(of terms: [String], in text: String) -> Range<String.Index>? {
        terms.compactMap { text.range(of: $0, options: options) }.min { $0.lowerBound < $1.lowerBound }
    }

    static func snippet(_ terms: [String], in text: String, length: Int = 60) -> String {
        let lines = text.components(separatedBy: "\n")
        for line in lines where range(of: terms, in: line) != nil {
            let line = plain(line)
            guard let found = range(of: terms, in: line) else { continue }
            let start = line.index(found.lowerBound, offsetBy: -length / 3, limitedBy: line.startIndex) ?? line.startIndex
            let end = line.index(start, offsetBy: length, limitedBy: line.endIndex) ?? line.endIndex
            let head = start > line.startIndex ? "…" : ""
            let tail = end < line.endIndex ? "…" : ""
            return "\(head)\(line[start..<end])\(tail)"
        }
        // 題名や科目名だけで見つかった時は、本文の初めを出す
        let first = lines.lazy.filter { !$0.hasPrefix("#") }.map(plain).first { !$0.isEmpty }
        return String((first ?? "").prefix(length))
    }

    /// 「-」「**」「[28:40]」などの記号を外す
    private static func plain(_ line: String) -> String {
        NoteLine(line).text.replacing(#/^#+\s*|\*\*/#, with: "")
    }
}
