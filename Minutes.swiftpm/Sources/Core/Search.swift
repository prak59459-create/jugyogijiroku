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

    /// 文字起こしのファイルから探す。途中でやめた時は、それまでに見つけたものを返す。
    static func find(_ terms: [String], inFiles files: [(id: String, url: URL)]) -> [String: Hit] {
        var found: [String: Hit] = [:]
        for file in files where !Task.isCancelled {
            guard let data = try? Data(contentsOf: file.url), mayFind(terms, inFile: data),
                  let transcript = try? JSONDecoder().decode(Transcript.self, from: data) else { continue }
            found[file.id] = find(terms, in: transcript)
        }
        return found
    }

    /// 文字起こしのファイルに、言葉が入っていそうか。読み解くのは遅いので、入っていないファイルを先に除く。
    static func mayFind(_ terms: [String], inFile data: Data) -> Bool {
        terms.allSatisfy { term in
            // 漢字とひらがなは、書き方が 1 通りしかない
            let parts = term.precomposedStringWithCanonicalMapping.split { !Letters.isKanji($0) && !Letters.isHiragana($0) }
            if !parts.isEmpty { return parts.allSatisfy { contains(Data($0.utf8), in: data) } }
            // ファイルの中では、書き方が変わる記号
            if term.contains(where: { $0 == Character("\"") || $0 == Character("\\") }) { return true }
            return containsAll([term], in: String(decoding: data, as: UTF8.self))
        }
    }

    private static func contains(_ word: Data, in data: Data) -> Bool {
        data.withUnsafeBytes { all in
            word.withUnsafeBytes { part in
                guard let start = all.baseAddress, let first = part.baseAddress else { return false }
                return memmem(start, all.count, first, part.count) != nil
            }
        }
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

/// たくさんの言葉のうち、文に出てくるものを、文を 1 度読むだけで探す。
/// 言葉を 1 文字ずつの枝分かれにしておき、文のそれぞれの文字から、枝をたどれる所まで進む。
struct WordFinder {
    private struct Branch {
        var next: [UInt16: Int] = [:]
        /// ここまでで 1 つの言葉になる
        var word: String?
    }

    private var branches = [Branch()]

    init(_ words: Set<String>) {
        for word in words {
            var place = 0
            for unit in word.utf16 {
                if let next = branches[place].next[unit] {
                    place = next
                } else {
                    branches.append(Branch())
                    branches[place].next[unit] = branches.count - 1
                    place = branches.count - 1
                }
            }
            branches[place].word = word
        }
    }

    func words(in text: String) -> Set<String> {
        let units = Array(text.utf16)
        var found: Set<String> = []
        for start in units.indices {
            var place = 0, index = start
            while index < units.count, let next = branches[place].next[units[index]] {
                place = next
                index += 1
                if let word = branches[place].word { found.insert(word) }
            }
        }
        return found
    }
}
