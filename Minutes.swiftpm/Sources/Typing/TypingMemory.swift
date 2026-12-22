/// 選んだ変換を覚えておき、次から先に出す
struct TypingMemory {
    struct Word: Codable, Hashable {
        var reading: String
        var text: String
    }

    /// 新しいものほど後ろ
    private(set) var words: [Word]
    /// 読みごとの表記。新しいものほど前。
    private var texts: [String: [String]]

    init(_ words: [Word] = []) {
        self.words = words
        texts = Dictionary(grouping: words.reversed()) { $0.reading }.mapValues { $0.map { $0.text } }
    }

    var isEmpty: Bool { words.isEmpty }

    mutating func learn(_ learned: [Word]) {
        for word in learned {
            words.removeAll { $0 == word }
            words.append(word)
            texts[word.reading] = [word.text] + texts(for: word.reading).filter { $0 != word.text }
        }
        while words.count > 2_000 {
            let oldest = words.removeFirst()
            texts[oldest.reading]?.removeAll { $0 == oldest.text }
        }
    }

    func texts(for reading: String) -> [String] { texts[reading] ?? [] }

    /// 読みの続きまで含めて覚えているもの。新しい順。
    func completions(of reading: String) -> [Word] {
        words.reversed().filter { $0.reading.hasPrefix(reading) && $0.reading != reading }
    }
}
