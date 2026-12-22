/// 打っている途中の、まだ決まっていない文字
struct Composer {
    /// かなになった分
    private(set) var reading = ""
    /// まだかなにならないローマ字
    private(set) var rest = ""
    private(set) var candidates: [KanaConverter.Candidate] = []
    /// 空白キーで選んでいる候補
    private(set) var selected: Int?
    /// 辞書を読めない時は nil。その時も、かなは打てる。
    var converter: KanaConverter?

    init(converter: KanaConverter? = nil) { self.converter = converter }

    var isEmpty: Bool { reading.isEmpty && rest.isEmpty }

    /// 入力欄に出しておく文字
    var text: String {
        guard let selected else { return reading + rest }
        return candidates[selected].text + left(after: candidates[selected])
    }

    // どの操作も、決まった文字を返す

    mutating func add(_ character: Character, asRomaji: Bool) -> String {
        // 候補を選んだまま次を打ったら、その候補に決める
        let done = selected == nil ? "" : confirmSelected()
        if asRomaji {
            let (kana, unfinished) = Romaji.convert(rest + String(character))
            reading += kana
            rest = unfinished
        } else {
            reading += Romaji.finished(rest) + String(character)
            rest = ""
        }
        refresh()
        return done
    }

    /// 直前のかなに濁点などを付ける。切り替えられない文字なら何もしない。
    mutating func modifyLast() {
        guard selected == nil, rest.isEmpty, let last = reading.last, let changed = Kana.modified(last) else { return }
        reading.removeLast()
        reading.append(changed)
        refresh()
    }

    mutating func deleteLast() {
        if selected != nil {
            selected = nil
        } else if !rest.isEmpty {
            rest.removeLast()
            refresh()
        } else if !reading.isEmpty {
            reading.removeLast()
            refresh()
        }
    }

    /// 次の候補を選ぶ。候補がなければ false。
    mutating func selectNext() -> Bool {
        guard !candidates.isEmpty else { return false }
        selected = selected.map { ($0 + 1) % candidates.count } ?? 0
        return true
    }

    /// 候補に決める。読みの一部だけの候補なら、残りは打っている途中のままにする。
    mutating func choose(_ index: Int) -> String {
        guard candidates.indices.contains(index) else { return "" }
        let candidate = candidates[index]
        let remaining = left(after: candidate)
        converter?.memory.learn(candidate.words)
        (reading, rest) = Romaji.convert(remaining)
        refresh()
        return candidate.text
    }

    /// 選んでいる候補に決める。選んでいなければ、打った文字のまま決める。
    mutating func confirmSelected() -> String {
        guard let selected else { return confirm() }
        return choose(selected)
    }

    /// 出している文字のまま、すべて決める
    mutating func confirm() -> String {
        var done = ""
        if let selected { done = choose(selected) }
        done += reading + Romaji.finished(rest)
        clear()
        return done
    }

    mutating func clear() {
        reading = ""
        rest = ""
        refresh()
    }

    /// 変換に使う読み。最後の n は「ん」と見る。
    private var whole: String { rest == "n" ? reading + "ん" : reading }

    /// 候補に決めた後に残る文字
    private func left(after candidate: KanaConverter.Candidate) -> String {
        String(whole.dropFirst(candidate.length)) + (rest == "n" ? "" : rest)
    }

    private mutating func refresh() {
        selected = nil
        let reading = whole
        candidates = converter?.candidates(for: reading) ?? []
    }
}
