import Foundation

/// かな漢字変換の辞書。Tools/make_dictionary.py で作ったファイルを、メモリに広げずにそのまま引く。
/// Swift Playground は最適化なしでビルドするので、1 文字ごとの処理を少なくしてある。
public final class KanaDictionary: @unchecked Sendable {
    /// 単語 1 つ。表記は使う時に作る。
    public struct Entry {
        /// 品詞の組の番号
        public var pair: Int
        var cost: Int
        fileprivate var offset: Int
    }

    /// いちばん長い読み
    public static let longest = 18

    private let file: NSData
    private let labels: UnsafeRawPointer
    private let counts: UnsafePointer<UInt8>
    private let starts: UnsafePointer<UInt32>
    private let bits: UnsafePointer<UInt64>
    private let ranks: UnsafePointer<UInt32>
    private let lists: UnsafePointer<UInt32>
    private let words: UnsafeRawPointer
    private let pairs: UnsafePointer<UInt16>
    private let rows: UnsafePointer<UInt16>
    private let columns: UnsafePointer<UInt16>
    private let kinds: UnsafePointer<UInt8>
    private let table: UnsafePointer<UInt8>
    private let nodeCount: Int
    private let width: Int

    /// 辞書にない語と、数に付ける品詞
    let noun: Int
    let arabicNumber: Int
    let kanjiNumber: Int

    public init(url: URL) throws {
        let data = try NSData(contentsOf: url, options: .alwaysMapped)
        let base = data.bytes, sections = 12, header = 4 + 4 * (sections + 5)
        guard data.length > header, memcmp(base, "MJD1", 4) == 0 else { throw CocoaError(.fileReadCorruptFile) }
        func number(_ index: Int) -> Int { Int(base.loadUnaligned(fromByteOffset: 4 + 4 * index, as: UInt32.self)) }
        func section<T>(_ index: Int, _ type: T.Type) -> UnsafePointer<T> { (base + number(index)).assumingMemoryBound(to: type) }
        guard (0..<sections).allSatisfy({ number($0) < data.length }) else { throw CocoaError(.fileReadCorruptFile) }
        file = data
        labels = base + number(0)
        counts = section(1, UInt8.self)
        starts = section(2, UInt32.self)
        bits = section(3, UInt64.self)
        ranks = section(4, UInt32.self)
        lists = section(5, UInt32.self)
        words = base + number(6)
        pairs = section(7, UInt16.self)
        rows = section(8, UInt16.self)
        columns = section(9, UInt16.self)
        kinds = section(10, UInt8.self)
        table = section(11, UInt8.self)
        nodeCount = number(sections)
        width = number(sections + 1)
        noun = number(sections + 2)
        arabicNumber = number(sections + 3)
        kanjiNumber = number(sections + 4)
    }

    // MARK: 読みの木

    private static let symbols: [Character] = Array("ー・、。？！「」（）…〜0123456789")

    /// 読みに使える文字の番号。使えなければ nil。
    public static func code(_ character: Character) -> UInt8? {
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return nil }
        if (0x3041...0x3096).contains(scalar.value) { return UInt8(scalar.value - 0x3040) }
        return symbols.firstIndex(of: character).map { UInt8(0x60 + $0) }
    }

    private func firstChild(_ node: Int) -> Int {
        var first = Int(starts[node >> 4])
        for index in (node & ~15)..<node { first += Int(counts[index]) }
        return first
    }

    /// 根は 0
    func child(of node: Int, _ code: UInt8) -> Int? {
        let count = Int(counts[node])
        guard count > 0 else { return nil }
        guard let found = memchr(labels + firstChild(node), Int32(code), count) else { return nil }
        return labels.distance(to: UnsafeRawPointer(found))
    }

    /// 番号が node より小さい節に、読みがいくつあるか
    private func rank(_ node: Int) -> Int {
        guard node < nodeCount else { return Int(ranks[(nodeCount - 1) >> 6]) + bits[(nodeCount - 1) >> 6].nonzeroBitCount }
        return Int(ranks[node >> 6]) + (bits[node >> 6] & ((1 << UInt64(node & 63)) - 1)).nonzeroBitCount
    }

    private func isReading(_ node: Int) -> Bool { bits[node >> 6] >> UInt64(node & 63) & 1 == 1 }

    // MARK: 単語

    /// この節で終わる読みの単語。よく使う順。
    public func entries(at node: Int) -> [Entry] {
        guard isReading(node) else { return [] }
        var found: [Entry] = []
        var offset = start(ofList: rank(node))
        while true {
            found.append(self.entry(at: offset))
            if isLast(offset) { return found }
            offset = next(after: offset)
        }
    }

    private func byte(_ offset: Int) -> Int { Int(words.load(fromByteOffset: offset, as: UInt8.self)) }
    private func isLast(_ offset: Int) -> Bool { byte(offset) & 0x80 != 0 }

    private func start(ofList index: Int) -> Int {
        var offset = Int(lists[index >> 3])
        for _ in 0..<(index & 7) {
            while !isLast(offset) { offset = next(after: offset) }
            offset = next(after: offset)
        }
        return offset
    }

    private func entry(at offset: Int) -> Entry {
        let pair = byte(offset + 1)
        guard pair == 255 else { return Entry(pair: pair, cost: byte(offset + 2), offset: offset) }
        return Entry(pair: Int(words.loadUnaligned(fromByteOffset: offset + 2, as: UInt16.self)), cost: byte(offset + 4), offset: offset)
    }

    private func next(after offset: Int) -> Int {
        let units = byte(offset) >> 4 & 7
        let body = offset + (byte(offset + 1) == 255 ? 5 : 3)
        return units == 7 ? body + 1 + 2 * byte(body) : body + 2 * units
    }

    /// 単語の表記。reading はその単語の読み。
    func surface(of entry: Entry, reading: ArraySlice<Character>) -> String {
        let tail = byte(entry.offset) & 15
        if tail == 14 { return String(reading) }
        if tail == 15 { return Kana.katakana(String(reading)) }
        var units = byte(entry.offset) >> 4 & 7
        var body = entry.offset + (byte(entry.offset + 1) == 255 ? 5 : 3)
        if units == 7 {
            units = byte(body)
            body += 1
        }
        let head = (0..<units).map { words.loadUnaligned(fromByteOffset: body + 2 * $0, as: UInt16.self) }
        return String(decoding: head, as: UTF16.self) + String(reading.suffix(tail))
    }

    /// 読みがこの先に続く単語のうち、よく使うもの
    func completions(of node: Int, limit: Int) -> [(entry: Entry, reading: String)] {
        var found: [(entry: Entry, node: Int)] = []
        var level = node..<(node + 1), left = 3_000
        for extra in 1...8 {
            level = firstChild(level.lowerBound)..<(level.upperBound < nodeCount ? firstChild(level.upperBound) : nodeCount)
            // 広がりすぎた所は、時間がかかるわりに当たらない
            left -= level.count
            guard !level.isEmpty, left > 0 else { break }
            for node in level where isReading(node) {
                var entry = self.entry(at: start(ofList: rank(node)))
                // まだ打っていない文字が多いものほど、後ろにする
                entry.cost += extra * 6
                found.append((entry, node))
            }
        }
        return found.sorted { $0.entry.cost < $1.entry.cost }.prefix(limit).map { ($0.entry, reading(of: $0.node, below: node)) }
    }

    /// 節から根の側へたどって、top より先の読みを作る
    private func reading(of node: Int, below top: Int) -> String {
        var node = node, characters: [Character] = []
        while node > top {
            let code = labels.load(fromByteOffset: node, as: UInt8.self)
            characters.append(code < 0x60 ? Character(Unicode.Scalar(0x3040 + UInt32(code))!) : KanaDictionary.symbols[Int(code) - 0x60])
            node = parent(of: node)
        }
        return String(characters.reversed())
    }

    private func parent(of node: Int) -> Int {
        // 最初の子の番号は、節の番号の順に大きくなる
        var low = 0, high = (nodeCount - 1) >> 4
        while low < high {
            let middle = (low + high + 1) / 2
            if Int(starts[middle]) <= node { low = middle } else { high = middle - 1 }
        }
        var parent = low << 4, first = Int(starts[low])
        while first + Int(counts[parent]) <= node {
            first += Int(counts[parent])
            parent += 1
        }
        return parent
    }

    // MARK: 品詞

    public enum Kind: UInt8 {
        /// 前の語に付く（助詞など）
        case suffix = 0
        case word = 1
        /// 次の語に付く（接頭詞）
        case prefix = 2
    }

    public func row(_ pair: Int) -> Int { Int(rows[Int(pairs[2 * pair + 1])]) }
    func column(_ pair: Int) -> Int { Int(columns[Int(pairs[2 * pair])]) }
    public func kind(_ pair: Int) -> Kind { Kind(rawValue: kinds[Int(pairs[2 * pair])]) ?? .word }
    /// 文の始まりと終わり
    public var edge: (row: Int, column: Int) { (Int(rows[0]), Int(columns[0])) }

    /// 続けた時の重み。小さいほど自然。
    public func connection(_ row: Int, _ column: Int) -> Int { Int(table[row * width + column]) }
}

public enum Kana {
    public static func isHiragana(_ character: Character) -> Bool {
        character.unicodeScalars.count == 1 && character.unicodeScalars.allSatisfy { (0x3041...0x3096).contains($0.value) }
    }

    static func katakana(_ text: String) -> String { shifted(text, by: 0x60, in: 0x3041...0x3096) }

    private static func shifted(_ text: String, by distance: UInt32, in range: ClosedRange<UInt32>) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            result.append(range.contains(scalar.value) ? Unicode.Scalar(scalar.value + distance)! : scalar)
        }
        return String(result)
    }

    /// 濁点、半濁点、小さい字を順に切り替える
    static func modified(_ character: Character) -> Character? {
        for group in groups {
            guard let index = group.firstIndex(of: character) else { continue }
            return group[(index + 1) % group.count]
        }
        return nil
    }

    private static let groups: [[Character]] = [
        "あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ", "かが", "きぎ", "くぐ", "けげ", "こご", "さざ", "しじ", "すず", "せぜ", "そぞ",
        "ただ", "ちぢ", "つっづ", "てで", "とど", "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ", "やゃ", "ゆゅ", "よょ", "わゎ",
    ].map { Array($0) }
}
