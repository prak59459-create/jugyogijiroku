import Foundation
import MinutesEngine

/// 全文検索。大文字と小文字、全角と半角を区別しない。
/// 濁点は区別する（区別しないと「が」と「か」が同じになる）。
public enum Search {
    public struct Hit: Equatable, Sendable {
        /// 見つかった所の前後
        public var snippet: String
        /// 文字起こしで見つかった時の時刻
        public var time: Double?

        public init(snippet: String, time: Double? = nil) {
            self.snippet = snippet
            self.time = time
        }
    }

    /// 空白で区切った語。すべてを含むものだけを見つける。
    public static func terms(_ query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    public static func find(_ terms: [String], in minutes: Minutes) -> Hit? { hit(terms.map { SearchWord($0) }, minutes) }

    public static func find(_ terms: [String], in all: [String: Minutes]) -> [String: Hit] {
        let words = terms.map { SearchWord($0) }
        return all.compactMapValues { hit(words, $0) }
    }

    public static func find(_ terms: [String], in transcript: Transcript) -> Hit? { hit(terms.map { SearchWord($0) }, transcript) }

    public static func find(_ terms: [String], in text: String) -> Hit? {
        let words = terms.map { SearchWord($0) }
        return !words.isEmpty && words.allSatisfy { $0.isIn(text) } ? Hit(snippet: snippet(words, text)) : nil
    }

    /// 文字起こしのファイルから探す。途中でやめた時は、それまでに見つけたものを返す。
    public static func find(_ terms: [String], inFiles files: [(id: String, url: URL)]) -> [String: Hit] {
        let words = terms.map { SearchWord($0) }
        guard !words.isEmpty else { return [:] }
        var found: [String: Hit] = [:]
        for file in files where !Task.isCancelled {
            // 読み解くのは遅いので、言葉の入っていないファイルを先に除く
            guard let data = try? Data(contentsOf: file.url), data.withUnsafeBytes({ bytes in words.allSatisfy { $0.mayBeIn(bytes, isFile: true) } }) else { continue }
            if let hit = quickHit(words, data) {
                found[file.id] = hit
            } else if let transcript = try? JSONDecoder().decode(Transcript.self, from: data) {
                found[file.id] = hit(words, transcript)
            }
        }
        return found
    }

    /// よく出る言葉は、どのファイルにもある。全部を読み解くと遅いので、言葉のありそうな発言だけを、初めから順に読み解く。
    private static func quickHit(_ words: [SearchWord], _ data: Data) -> Hit? {
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Hit? in
            let decoder = JSONDecoder(), starts = TextBytes.objectStarts(bytes)
            var missing = words, first: Utterance?
            for (index, start) in starts.enumerated() {
                let next = index + 1 < starts.count ? starts[index + 1] : bytes.count
                let part = UnsafeRawBufferPointer(rebasing: bytes[start..<next])
                guard missing.contains(where: { $0.mayBeIn(part, isFile: true) }), let end = TextBytes.objectEnd(bytes, from: start),
                      let utterance = try? decoder.decode(Utterance.self, from: Data(bytes[start..<end])) else { continue }
                missing.removeAll { $0.isIn(utterance.text) }
                if first == nil, missing.count < words.count { first = utterance }
                if missing.isEmpty { break }
            }
            guard missing.isEmpty, let first else { return nil }
            return Hit(snippet: snippet(words, first.text), time: first.start)
        }
    }

    private static func hit(_ words: [SearchWord], _ minutes: Minutes) -> Hit? {
        let texts = [minutes.title, minutes.subject, minutes.body]
        guard !words.isEmpty, words.allSatisfy({ word in texts.contains { word.isIn($0) } }) else { return nil }
        return Hit(snippet: snippet(words, minutes.body))
    }

    private static func hit(_ words: [SearchWord], _ transcript: Transcript) -> Hit? {
        guard !words.isEmpty, words.allSatisfy({ word in transcript.utterances.contains { word.isIn($0.text) } }) else { return nil }
        let place = transcript.utterances.first { utterance in words.contains { $0.isIn(utterance.text) } }
        return Hit(snippet: snippet(words, place?.text ?? ""), time: place?.start)
    }

    /// 言葉のある行の、言葉の前後
    private static func snippet(_ words: [SearchWord], _ text: String, length: Int = 60) -> String {
        let lines = text.splitLines
        for line in lines where words.contains(where: { $0.isIn(line) }) {
            let line = plain(line)
            guard let found = words.compactMap({ $0.place(in: line) }).min(by: { $0.lowerBound < $1.lowerBound }) else { continue }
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
        var text = Substring(NoteLine(line).text)
        if text.first == Character("#") { text = text.drop { $0 == Character("#") }.drop(while: \.isWhitespace) }
        return text.replacingOccurrences(of: "**", with: "")
    }
}
