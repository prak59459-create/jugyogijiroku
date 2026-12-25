/// 読みを単語に区切る、すべての区切り方。いちばん自然につながる並びを選ぶ。
public struct KanaLattice {
    public struct Word {
        public var start: Int
        public var end: Int
        public var row: Int
        var column: Int
        public var kind: KanaDictionary.Kind
        /// 重み。小さいほどよく使う。
        var cost: Int
        /// 読みの先頭からこの単語までの重みの合計
        public var best = 0
        /// 辞書の単語。その場で作ったものは text に表記を入れる。
        public var entry: KanaDictionary.Entry?
        public var text = ""

        public init(
            start: Int,
            end: Int,
            row: Int,
            column: Int,
            kind: KanaDictionary.Kind,
            cost: Int,
            best: Int = 0,
            entry: KanaDictionary.Entry? = nil,
            text: String = ""
        ) {
            self.start = start
            self.end = end
            self.row = row
            self.column = column
            self.kind = kind
            self.cost = cost
            self.best = best
            self.entry = entry
            self.text = text
        }
    }

    private let dictionary: KanaDictionary
    public private(set) var reading: [Character] = []
    /// 終わりの位置ごとの単語
    private var words: [[Word]] = [[]]
    /// 位置ごとに、そこまでの重みを品詞の行ごとに 1 つずつ
    private var states: [[(row: Int, cost: Int)]]
    /// 位置ごとに、それぞれの始まりから読みをたどった辞書の節。-1 は、もう続きがない。
    private var nodes: [[Int]] = [[]]

    init(_ dictionary: KanaDictionary) {
        self.dictionary = dictionary
        states = [[(dictionary.edge.row, 0)]]
    }

    public mutating func removeLast() {
        reading.removeLast()
        words.removeLast()
        states.removeLast()
        nodes.removeLast()
    }

    public mutating func append(_ character: Character, memory: TypingMemory) {
        let code = KanaDictionary.code(character)
        reading.append(character)
        let end = reading.count
        var reached = nodes[end - 1]
        reached.append(0)
        var found: [Word] = []
        for start in max(0, end - KanaDictionary.longest)..<end where reached[start] >= 0 {
            reached[start] = code.flatMap { dictionary.child(of: reached[start], $0) } ?? -1
            guard reached[start] >= 0 else { continue }
            for entry in dictionary.entries(at: reached[start]) {
                found.append(word(start, end, pair: entry.pair, cost: entry.cost, entry: entry))
            }
        }
        if !memory.isEmpty { found += learned(end, among: found, memory: memory) }
        found += numbers(end)
        if !found.contains(where: { $0.start == end - 1 }) {
            // 辞書にない文字は、そのまま残す
            found.append(word(end - 1, end, pair: dictionary.noun, cost: 250, text: String(character)))
        }

        var known: [Int: Int] = [:]
        for index in found.indices {
            let word = found[index], key = word.start << 16 | word.column
            if known[key] == nil {
                var lowest = Int.max
                for state in states[word.start] { lowest = min(lowest, state.cost + dictionary.connection(state.row, word.column)) }
                known[key] = lowest
            }
            found[index].best = known[key]! + word.cost
        }
        var lowest: [Int: Int] = [:]
        for word in found { lowest[word.row] = min(lowest[word.row] ?? .max, word.best) }

        words.append(found)
        states.append(lowest.map { ($0.key, $0.value) })
        nodes.append(reached)
    }

    private func word(_ start: Int, _ end: Int, pair: Int, cost: Int, entry: KanaDictionary.Entry? = nil, text: String = "") -> Word {
        Word(
            start: start, end: end, row: dictionary.row(pair), column: dictionary.column(pair), kind: dictionary.kind(pair), cost: cost,
            entry: entry, text: text)
    }

    /// 前に選んだ表記は、同じ読みのほかの語より先にする
    private func learned(_ end: Int, among found: [Word], memory: TypingMemory) -> [Word] {
        var result: [Word] = []
        for start in max(0, end - 24)..<end {
            for (age, text) in memory.texts(for: String(reading[start..<end])).prefix(4).enumerated() {
                let same = found.filter { $0.start == start }
                let match = same.first { self.text(of: $0) == text }
                let cost = max(0, (same.map { $0.cost }.min() ?? 60) - 16) + age * 3
                var word = match ?? self.word(start, end, pair: dictionary.noun, cost: cost)
                (word.cost, word.text, word.entry) = (cost, text, nil)
                result.append(word)
            }
        }
        return result
    }

    private func numbers(_ end: Int) -> [Word] {
        var result: [Word] = []
        for start in max(0, end - KanaDictionary.longest)..<max(0, end - 2) {
            guard let value = KanaNumber.value(of: reading[start..<end]) else { continue }
            let cost = value == 10 || value == 100 ? 38 : 30
            result.append(word(start, end, pair: dictionary.arabicNumber, cost: cost, text: KanaNumber.arabic(value)))
            result.append(word(start, end, pair: dictionary.kanjiNumber, cost: cost + 25, text: KanaNumber.kanji(value)))
        }
        return result
    }

    // MARK: 選ぶ

    public func text(of word: Word) -> String {
        guard let entry = word.entry else { return word.text }
        return dictionary.surface(of: entry, reading: reading[word.start..<word.end])
    }

    public func text(of path: [Word]) -> String { path.map(text).joined() }

    /// 読みの先頭から end までの全体が 1 語になるもの。よく使う順。
    func wholeWords(end: Int) -> [Word] { words[end].filter { $0.start == 0 }.sorted { $0.cost < $1.cost } }

    /// 先頭から end までを区切った並びを、自然な順に count 個まで
    func paths(_ count: Int, end: Int) -> [[Word]] {
        struct Step {
            var word: Word
            /// この単語の後ろの重み
            var after: Int
            var next: Int
        }
        var steps: [Step] = []
        var queue = Queue()
        let edge = dictionary.edge.column
        let last = words[end].map { (word: $0, after: dictionary.connection($0.row, edge)) }
        // いちばん良いものから大きく離れた並びは、出しても選ばれない
        let limit = (last.map { $0.word.best + $0.after }.min() ?? 0) + 80
        func add(_ word: Word, after: Int, next: Int) {
            guard word.best + after <= limit else { return }
            steps.append(Step(word: word, after: after, next: next))
            queue.push(word.best + after, steps.count - 1)
        }
        for item in last { add(item.word, after: item.after, next: -1) }

        var found: [[Word]] = [], texts: Set<String> = []
        for _ in 0..<400 {
            guard found.count < count, let index = queue.pop() else { break }
            let step = steps[index]
            if step.word.start == 0 {
                var path: [Word] = [], position = index
                while position >= 0 {
                    path.append(steps[position].word)
                    position = steps[position].next
                }
                if texts.insert(text(of: path)).inserted { found.append(path) }
                continue
            }
            let after = step.after + step.word.cost
            for word in words[step.word.start] { add(word, after: after + dictionary.connection(word.row, step.word.column), next: index) }
        }
        return found
    }

    /// 最初の文節の読みの長さ
    static func firstPhrase(of path: [Word]) -> Int {
        var hasWord = false
        for word in path {
            if word.kind != .suffix, hasWord { return word.start }
            if word.kind != .prefix { hasWord = true }
        }
        return path.last?.end ?? 0
    }

    /// 重みの小さいものから取り出す
    private struct Queue {
        private var items: [(cost: Int, value: Int)] = []

        mutating func push(_ cost: Int, _ value: Int) {
            items.append((cost, value))
            var index = items.count - 1
            while index > 0, items[(index - 1) / 2].cost > items[index].cost {
                items.swapAt(index, (index - 1) / 2)
                index = (index - 1) / 2
            }
        }

        mutating func pop() -> Int? {
            guard let first = items.first else { return nil }
            let last = items.removeLast()
            guard !items.isEmpty else { return first.value }
            items[0] = last
            var index = 0
            while true {
                var smallest = index
                for child in [2 * index + 1, 2 * index + 2] where child < items.count && items[child].cost < items[smallest].cost { smallest = child }
                if smallest == index { return first.value }
                items.swapAt(index, smallest)
                index = smallest
            }
        }
    }
}
