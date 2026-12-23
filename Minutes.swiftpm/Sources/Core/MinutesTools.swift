import Foundation

/// 議事録の長さ
enum MinutesLength: String, Codable, CaseIterable, Identifiable, Sendable {
    case short, normal, detailed
    var id: String { rawValue }

    var label: String {
        switch self {
        case .short: "短い"
        case .normal: "ふつう"
        case .detailed: "くわしい"
        }
    }

    /// 頼み方に足す文。ふつうの時は、何も足さない。
    var request: String? {
        switch self {
        case .short: "全体を短くまとめてください。要点は3つから5つ、授業の流れは2つか3つの文、AIの補足は1つか2つにします。"
        case .normal: nil
        case .detailed: "理由、例、先生の説明も入れて、くわしく書いてください。要点は8つから12、授業の流れは6つから10の文、AIの補足は3つから5つにします。"
        }
    }
}

/// 議事録の行が、授業のどの発言をもとにしているか
enum SourceFinder {
    /// 行の言葉と、発言の言葉の重なり（0 から 1）
    static func overlap(_ line: String, _ text: String) -> Double {
        let mine = bigrams(line)
        guard !mine.isEmpty else { return 0 }
        return Double(mine.intersection(bigrams(text)).count) / Double(mine.count)
    }

    /// 行の時刻か、言葉の重なりから、もとの発言を見つける。近いものから。
    static func sources(for line: String, in utterances: [Utterance], limit: Int = 3) -> [Utterance] {
        let spoken = utterances.filter { $0.aside != true && !$0.text.isEmpty }
        let times = NoteLine(line).times
        if !times.isEmpty {
            return times.compactMap { time in spoken.last { $0.start <= time + 1 } ?? spoken.first }.reduce(into: []) { found, utterance in
                if !found.contains(utterance) { found.append(utterance) }
            }
        }
        let content = NoteLine(line).text
        let scored = spoken.indices.map { index -> (Int, Double) in
            // 次の発言ともつなげて比べる。1 つの文が 2 つの発言にまたがることがある。同じくらいなら、その発言だけで合う方を先にする。
            let window = spoken[index...min(index + 1, spoken.count - 1)].map(\.text).joined()
            return (index, max(overlap(content, spoken[index].text), overlap(content, window) * 0.95))
        }
        return scored.filter { $0.1 >= 0.25 }.sorted { $0.1 > $1.1 }.prefix(limit).map { spoken[$0.0] }
    }

    /// 授業の中に、行の言葉がどれだけあるか（0 から 1）
    static func support(of line: String, in utterances: [Utterance]) -> Double {
        let content = NoteLine(line).text.replacing(#/[\[【［][0-9:\-–〜~\s]+[\]】］]/#, with: "")
        guard bigrams(content).count >= 4 else { return 1 }
        let spoken = utterances.filter { $0.aside != true }
        var best = 0.0
        for index in spoken.indices {
            let window = spoken[index...min(index + 3, spoken.count - 1)].map(\.text).joined()
            best = max(best, overlap(content, window))
            if best >= 0.9 { break }
        }
        return best
    }

    /// 句読点と空白を除いた、隣り合う 2 文字
    static func bigrams(_ text: String) -> Set<String> {
        let letters = Array(text.filter { !$0.isWhitespace && !$0.isPunctuation && !$0.isSymbol })
        guard letters.count >= 2 else { return [] }
        return Set((0..<letters.count - 1).map { String(letters[$0...$0 + 1]) })
    }
}

/// 先生が「テストに出す」「大事」などと強調した所
struct Emphasis: Equatable, Hashable, Sendable {
    enum Kind: String, Sendable {
        case exam, important
    }

    var time: Double
    var text: String
    var kind: Kind
}

enum EmphasisFinder {
    private static let exam = #/テストに出|試験に出|テストで出|入試に出|テストに出す|テスト範囲|出題/#
    private static let important = #/大事|重要|覚えて|必ず|ポイント|線を引|マーカー|気を付け|気をつけ|注意して|ここが大切|大切な/#

    static func find(in transcript: Transcript, marks: [Mark]) -> [Emphasis] {
        let spoken = transcript.utterances.filter { $0.aside != true && $0.speaker == .teacher }
        var found: [Emphasis] = []
        for utterance in spoken {
            if utterance.text.contains(exam) {
                found.append(Emphasis(time: utterance.start, text: utterance.text, kind: .exam))
            } else if utterance.text.contains(important) {
                found.append(Emphasis(time: utterance.start, text: utterance.text, kind: .important))
            }
        }
        // 録音中に付けた印
        for mark in marks where mark.kind == .exam || mark.kind == .important {
            guard let utterance = transcript.utterances.last(where: { $0.start <= mark.time }) ?? transcript.utterances.first else { continue }
            let kind: Emphasis.Kind = mark.kind == .exam ? .exam : .important
            if let index = found.firstIndex(where: { $0.time == utterance.start }) {
                if kind == .exam { found[index].kind = .exam }
            } else {
                found.append(Emphasis(time: utterance.start, text: utterance.text, kind: kind))
            }
        }
        return found.sorted { $0.time < $1.time }
    }
}

/// 何回分かの議事録や、1 週間の議事録を、1 つにまとめる
enum MinutesDigest {
    static let unitPrefix = "matome-"
    static let weekPrefix = "matome-week-"

    static func isDigest(_ id: String) -> Bool { id.hasPrefix(unitPrefix) }

    /// まとめに使う、議事録の大事な部分
    static func essence(of minutes: Minutes, limit: Int = 1200) -> String {
        let keep = [SubjectTemplate.keyPoints, "重要語句", "公式・法則", "公式・定理", "人物・年号", "単語・熟語", "文法", SubjectTemplate.exam, SubjectTemplate.questions]
        let sections = MinutesText.sections(of: minutes.body).filter { keep.contains($0.heading) && !$0.isEmpty }
        let text = sections.map { "### \($0.heading)\n" + $0.lines.joined(separator: "\n") }.joined(separator: "\n")
        return "## \(minutes.date)（\(minutes.title)）\n" + String(text.prefix(limit))
    }

    static func unitPrompt(_ minutes: [Minutes], unit: String, subject: String) -> Prompt {
        Prompt(
            system: "あなたは、授業の議事録から、単元のまとめを作る係です。議事録にないことは書きません。",
            user: """
                次は\(subject)の「\(unit)」の授業の議事録\(minutes.count)回分です。単元全体のまとめを、日本語の Markdown で書いてください。
                見出しは「## 単元の要点」「## 大事な言葉」「## つながり」「## テストに出そうな所」の4つにします。
                単元の要点は、回をまたいで大事なことを、5つから10の箇条書きにします。つながりは、回ごとの内容がどうつながるかを、3つから5つの文で書きます。

                \(minutes.map { essence(of: $0) }.joined(separator: "\n\n"))
                """)
    }

    static func weekPrompt(_ minutes: [Minutes], subject: String) -> Prompt {
        Prompt(
            system: "あなたは、授業の議事録から、1 週間のまとめを作る係です。議事録にないことは書きません。",
            user: """
                次は、今週の\(subject)の授業の議事録です。今週習ったことを、3つから5つの箇条書きでまとめてください。見出しは書かず、箇条書きだけを書きます。

                \(minutes.map { essence(of: $0, limit: 700) }.joined(separator: "\n\n"))
                """)
    }

    /// 前回の要点と今日の要点から、つながりを書かせる
    static func connectionPrompt(previous: Minutes, current: String, subject: String) -> Prompt {
        Prompt(
            system: "あなたは、授業の議事録を作る係です。",
            user: """
                次は\(subject)の、前回の授業の要点と、今日の授業の要点です。前回の内容と今日の内容がどうつながっているかを、1つか2つの文で書いてください。文だけを書きます。

                前回（\(previous.date)「\(previous.title)」）:
                \(essence(of: previous, limit: 600))

                今日:
                \(String(current.prefix(800)))
                """)
    }

    /// 選んだ所だけを書き直させる
    static func rewritePrompt(heading: String, lines: [String], request: String, subject: String, passages: [String]) -> Prompt {
        let source = passages.isEmpty ? "" : "\n\n授業の文字起こし（関係する所）:\n" + passages.joined(separator: "\n")
        return Prompt(
            system: "あなたは、授業の議事録を直す係です。日本語の Markdown で書きます。",
            user: """
                次は\(subject)の授業の議事録の「\(heading)」の部分です。\(request)
                授業で話されていないことは書かないでください（AIの補足の時を除きます）。見出しは書かず、直した本文だけを書いてください。
                表にする時は「| 項目 | 内容 |」の形の Markdown の表に、流れ図にする時は「A → B → C」のように矢印でつないだ行にします。

                今の本文:
                \(lines.joined(separator: "\n"))\(source)
                """)
    }

    /// 書き直した答えから、本文だけを取り出す
    static func rewritten(_ output: String) -> [String] {
        var lines = output.components(separatedBy: "\n")
        // 見出しを書いてしまった時は除く
        lines.removeAll { $0.hasPrefix("#") }
        while lines.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeFirst() }
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        return lines
    }
}

extension MinutesText {
    /// 見出しの本文を置き換える。その見出しがなければ、自分のメモの前に足す。
    static func replacing(_ heading: String, with lines: [String], in body: String, after previous: String? = nil) -> String {
        var sections = MinutesText.sections(of: body)
        if let index = sections.firstIndex(where: { $0.heading == heading }) {
            sections[index].lines = lines
        } else {
            let place = previous.flatMap { name in sections.firstIndex { $0.heading == name }.map { $0 + 1 } }
                ?? sections.firstIndex { $0.heading == SubjectTemplate.memo } ?? sections.count
            sections.insert(Section(heading: heading, lines: lines), at: place)
        }
        return MinutesText.body(from: sections)
    }

    /// Markdown の表の行
    static func isTableRow(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("|") && trimmed.hasSuffix("|") && trimmed.count >= 3
    }

    /// 表の行を、ます目の文字に分ける。区切りの行（|---|）は nil。
    static func tableCells(_ line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let cells = trimmed.dropFirst().dropLast().components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        if cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0 == Character("-") || $0 == Character(":") } }) { return nil }
        return cells
    }

    /// 「A → B → C」の形の流れ。3 つ以上つながっている時だけ。
    static func flow(_ line: String) -> [String]? {
        let text = NoteLine(line).text
        let steps = text.components(separatedBy: "→").map { $0.trimmingCharacters(in: .whitespaces) }
        return steps.count >= 3 && steps.allSatisfy({ !$0.isEmpty && $0.count <= 40 }) ? steps : nil
    }
}
