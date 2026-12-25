/// 打っている途中の、まだ決まっていない文字
public struct Composer {
    /// かなになった分
    public private(set) var reading = ""
    /// まだかなにならないローマ字
    public private(set) var rest = ""
    public private(set) var candidates: [KanaConverter.Candidate] = []
    /// 空白キーで選んでいる候補
    public private(set) var selected: Int?
    /// 辞書を読めない時は nil。その時も、かなは打てる。
    public var converter: KanaConverter?
    /// 最後の「ん」を nn と打った
    private var endsWithNN = false
    /// nn の次に母音を打つと、「んい」とも「んに」とも読める。今は選んでいない方の読みと、その変換。
    private var other: (reading: String, converter: KanaConverter)?

    public init(converter: KanaConverter? = nil) { self.converter = converter }

    public var isEmpty: Bool { reading.isEmpty && rest.isEmpty }

    /// 入力欄に出しておく文字
    public var text: String {
        guard let selected else { return reading + rest }
        return candidates[selected].text + left(after: candidates[selected])
    }

    // どの操作も、決まった文字を返す

    public mutating func add(_ character: Character, asRomaji: Bool) -> String {
        // 候補を選んだまま次を打ったら、その候補に決める
        let done = selected == nil ? "" : confirmSelected()
        if asRomaji {
            let typed = rest + String(character)
            let (kana, unfinished) = Romaji.convert(typed)
            if endsWithNN, !kana.isEmpty, let first = typed.first, "aiueoy".contains(first), let converter {
                other = (reading: reading + Romaji.convert("n" + typed).kana, converter: converter)
            } else {
                other?.reading += kana
            }
            if !kana.isEmpty { endsWithNN = typed == "nn" }
            reading += kana
            rest = unfinished
        } else {
            let kana = Romaji.finished(rest) + String(character)
            other?.reading += kana
            endsWithNN = false
            reading += kana
            rest = ""
        }
        refresh()
        return done
    }

    /// 直前のかなに濁点などを付ける。切り替えられない文字なら何もしない。
    public mutating func modifyLast() {
        guard selected == nil, rest.isEmpty, let last = reading.last, let changed = Kana.modified(last) else { return }
        reading.removeLast()
        reading.append(changed)
        settle()
        refresh()
    }

    public mutating func deleteLast() {
        if selected != nil {
            selected = nil
        } else if !rest.isEmpty {
            rest.removeLast()
            refresh()
        } else if !reading.isEmpty {
            reading.removeLast()
            settle()
            refresh()
        }
    }

    /// 次の候補を選ぶ。候補がなければ false。
    public mutating func selectNext() -> Bool {
        guard !candidates.isEmpty else { return false }
        selected = selected.map { ($0 + 1) % candidates.count } ?? 0
        return true
    }

    /// 候補に決める。読みの一部だけの候補なら、残りは打っている途中のままにする。
    public mutating func choose(_ index: Int) -> String {
        guard candidates.indices.contains(index) else { return "" }
        let candidate = candidates[index]
        let remaining = left(after: candidate)
        converter?.memory.learn(candidate.words)
        (reading, rest) = Romaji.convert(remaining)
        settle()
        refresh()
        return candidate.text
    }

    /// 選んでいる候補に決める。選んでいなければ、打った文字のまま決める。
    public mutating func confirmSelected() -> String {
        guard let selected else { return confirm() }
        return choose(selected)
    }

    /// 出している文字のまま、すべて決める
    public mutating func confirm() -> String {
        var done = ""
        if let selected { done = choose(selected) }
        done += reading + Romaji.finished(rest)
        clear()
        return done
    }

    public mutating func clear() {
        reading = ""
        rest = ""
        settle()
        refresh()
    }

    /// 今の読みに決める
    private mutating func settle() {
        other = nil
        endsWithNN = false
    }

    /// 変換に使う読み。最後の n は「ん」と見る。
    private var whole: String { reading + ending }
    private var ending: String { rest == "n" ? "ん" : "" }

    /// 候補に決めた後に残る文字
    private func left(after candidate: KanaConverter.Candidate) -> String {
        String(whole.dropFirst(candidate.length)) + (rest == "n" ? "" : rest)
    }

    private mutating func refresh() {
        selected = nil
        let whole = whole, otherReading = other?.reading ?? "", otherWhole = otherReading + ending
        guard other != nil, var first = converter?.best(for: whole), var second = other?.converter.best(for: otherWhole) else {
            candidates = converter?.candidates(for: whole) ?? []
            return
        }
        let isBetter = second.cost < first.cost
        if isBetter {
            // もう一方の方が自然に読める
            let old = (reading: reading, converter: converter)
            reading = otherReading
            converter = other?.converter
            other = old.converter.map { (reading: old.reading, converter: $0) }
            swap(&first, &second)
        }
        let length = isBetter ? otherWhole.count : whole.count
        candidates = converter?.candidates(for: isBetter ? otherWhole : whole) ?? []
        // 同じくらい自然なら、もう一方の変換も 2 番目に出す。選んだら、打った分のすべてが決まる。
        let extra = KanaConverter.Candidate(text: second.candidate.text, length: length, words: second.candidate.words)
        guard second.cost < first.cost + 45, extra.text != first.candidate.text else { return }
        candidates.removeAll { $0.text == extra.text }
        candidates.insert(extra, at: min(1, candidates.count))
    }
}
