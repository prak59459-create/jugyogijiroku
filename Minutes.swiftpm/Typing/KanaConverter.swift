/// 読みから変換の候補を作る
public struct KanaConverter {
    public struct Candidate: Equatable {
        public var text: String
        /// 読みの先頭から何文字分か
        public var length: Int
        /// 選んだ時に覚える単語
        public var words: [TypingMemory.Word] = []
    }

    private let dictionary: KanaDictionary
    private var lattice: KanaLattice
    public var memory: TypingMemory {
        didSet { lattice = KanaLattice(dictionary) }
    }
    /// 今の科目の用語。ほかの候補より先に出す。
    public var terms: [TypingMemory.Word] = []

    public init(dictionary: KanaDictionary, memory: TypingMemory = TypingMemory()) {
        self.dictionary = dictionary
        self.memory = memory
        lattice = KanaLattice(dictionary)
    }

    public mutating func candidates(for reading: String) -> [Candidate] {
        read(Array(reading))
        let count = lattice.reading.count
        guard count > 0 else { return [] }
        var found: [Candidate] = [], texts: Set<String> = []
        func add(_ candidate: Candidate) {
            if texts.insert(candidate.text).inserted { found.append(candidate) }
        }
        let paths = lattice.paths(10, end: count)
        let katakana = Candidate(text: Kana.katakana(reading), length: count, words: [.init(reading: reading, text: Kana.katakana(reading))])

        terms.filter { $0.reading == reading }.prefix(3).forEach { add(Candidate(text: $0.text, length: count, words: [$0])) }
        paths.prefix(1).forEach { add(candidate($0)) }
        // 用語は、打ち終わる前から出す
        if count > 1 {
            terms.filter { $0.reading.hasPrefix(reading) && $0.reading != reading }.prefix(3)
                .forEach { add(Candidate(text: $0.text, length: count, words: [$0])) }
        }
        paths.dropFirst().prefix(2).forEach { add(candidate($0)) }
        predictions(reading).forEach { add($0) }
        if reading.contains(Character("ー")) { add(katakana) }
        paths.dropFirst(3).forEach { add(candidate($0)) }
        lattice.wholeWords(end: count).prefix(40).forEach { add(candidate([$0])) }
        add(Candidate(text: reading, length: count, words: [.init(reading: reading, text: reading)]))
        add(katakana)

        // 長い読みは、前から少しずつ選んで直せるようにする
        let phrase = paths.first.map(KanaLattice.firstPhrase) ?? count
        if phrase < count { lattice.paths(8, end: phrase).forEach { add(candidate($0)) } }
        for end in stride(from: count - 1, through: 1, by: -1) {
            lattice.wholeWords(end: end).prefix(end == phrase ? 12 : 3).forEach { add(candidate([$0])) }
        }
        return Array(found.prefix(80))
    }

    /// いちばん自然な変換と、その重み
    public mutating func best(for reading: String) -> (candidate: Candidate, cost: Int)? {
        read(Array(reading))
        guard let path = lattice.paths(1, end: lattice.reading.count).first, let last = path.last else { return nil }
        return (candidate(path), last.best + dictionary.connection(last.row, dictionary.edge.column))
    }

    /// 前の読みと違う所だけをやり直す
    private mutating func read(_ reading: [Character]) {
        let same = zip(lattice.reading, reading).prefix { $0 == $1 }.count
        while lattice.reading.count > same { lattice.removeLast() }
        for character in reading.dropFirst(same) { lattice.append(character, memory: memory) }
    }

    private func candidate(_ path: [KanaLattice.Word]) -> Candidate {
        let words = path.map { (word: $0, text: lattice.text(of: $0), reading: String(lattice.reading[$0.start..<$0.end])) }
        return Candidate(
            text: words.map { $0.text }.joined(), length: path.last?.end ?? 0,
            // 助詞など、かなのままの短い語は覚えない
            words: words.filter { $0.word.kind != .suffix || $0.text != $0.reading }.map { .init(reading: $0.reading, text: $0.text) })
    }

    /// 打ち終わる前に、続きを予想した語
    private func predictions(_ reading: String) -> [Candidate] {
        guard reading.count > 1 else { return [] }
        var found = memory.completions(of: reading).prefix(2).map { Candidate(text: $0.text, length: reading.count, words: [$0]) }
        var node = 0
        for character in reading {
            guard let code = KanaDictionary.code(character), let next = dictionary.child(of: node, code) else { return found }
            node = next
        }
        for (entry, rest) in dictionary.completions(of: node, limit: 4) {
            let whole = reading + rest
            let text = dictionary.surface(of: entry, reading: Array(whole)[...])
            found.append(Candidate(text: text, length: reading.count, words: [.init(reading: whole, text: text)]))
        }
        return found
    }
}
