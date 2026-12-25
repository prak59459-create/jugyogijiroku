import Foundation
import MinutesEngine

public struct Prompt: Equatable {
    public var system: String
    public var user: String
    /// 考える時の書き出し。何を考えるかを決めておかないと、小さいモデルは授業を最後まで読む前に考える長さを使い切る。
    public var thinking = ""

    public init(system: String, user: String, thinking: String = "") {
        self.system = system
        self.user = user
        self.thinking = thinking
    }

    public var count: Int { system.count + user.count }
}

/// 議事録を頼むための材料
public struct MinutesSource: Equatable {
    /// 日付、時限、科目
    public var lesson: String
    /// lines が何か。文字起こしか、そこから書き出したメモ。
    public var title: String
    public var lines: [String]
    public var words: [String]
    /// 日付が決まっている宿題とテスト
    public var schedule: [String]
    public var headings: [String]
    public var length = MinutesLength.normal
    /// 利用者の頼み方
    public var request = ""
    /// 板書やプリントの写真、手書きから読み取った文字
    public var board: [String] = []

    /// 名前を伏せる時などに、文章をすべて置き換える
    public func map(_ change: (String) -> String) -> MinutesSource {
        MinutesSource(
            lesson: change(lesson), title: title, lines: lines.map(change), words: words.map(change),
            schedule: schedule.map(change), headings: headings.map(change), length: length, request: change(request), board: board.map(change))
    }

    /// 長さと、利用者の頼み方。板書があれば、それも見せる。
    var wishes: [String] {
        var wishes: [String] = []
        if !board.isEmpty {
            wishes.append("板書・プリント・手書きのメモ（写真から読み取った文字。読み間違いがあります。授業の話と合わせて、要点や用語に使ってください）:\n" + board.joined(separator: "\n"))
        }
        if let line = length.request { wishes.append(line) }
        if !request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { wishes.append("書き方の希望: \(request)") }
        return wishes
    }

    /// 順番のまま、どれも同じくらいの長さで、length 字を超えないように分ける
    public func split(within length: Int) -> [MinutesSource] {
        let sizes = lines.map { $0.count + 1 }
        let total = sizes.reduce(0, +)
        let longest = sizes.max() ?? 0
        // 行の途中では分けないので、いちばん長い行のぶんだけ余らせておく
        let goal = max(length - longest, length / 2, 1)
        let count = max((total + goal - 1) / goal, 1)
        var parts = (1...count).map { number in
            var part = self
            part.title = "\(title)（\(count)つに分けたうちの\(number)つ目）"
            part.lines = []
            return part
        }
        var place = 0
        for (line, size) in zip(lines, sizes) {
            parts[(place + size / 2) * count / total].lines.append(line)
            place += size
        }
        return parts.filter { !$0.lines.isEmpty }
    }
}

public enum PromptBuilder {
    public static let system = """
        あなたは授業の議事録を作る係です。文字起こしだけを根拠に、日本語の Markdown で議事録を書きます。

        決まり:
        - 指定された見出しを、指定された名前と順番のまま「## 」で書く。前置き、あいさつ、作業の説明は書かない。
        - 要点には、特に大事なことだけを書く。
        - 授業の流れは、箇条書きにせず、3つから6つの文でまとめる。
        - 文字起こしにない事実は書かない。書くことがない見出しには「なし」とだけ書く。
        - 文字起こしには聞き間違いがある。文脈と用語から正しい語が分かる時は直して書く。
        - 「★」が付いた発言は必ず要点に入れる。
        - 数式は「y = ax + b」「3/2」「x²」のように、そのまま読める文字で書く。
        - 質疑応答は、生徒の質問ごとに「- Q: 質問」の行と「  - A: 答え」の行を書く。
        - 宿題は1件1行で「- [ ] 内容（期限: YYYY-MM-DD）」と書く。日付は文字起こしの（ ）の中のものを使う。期限が分からない時は「（期限: 不明）」と書く。
        - AIの補足には、授業で話されていない補足説明を2つか3つ書く。
        """

    /// 小さいモデルは長い文字起こしの前に書いた指示を忘れやすいので、間違えやすいことは最後に書く。
    /// 題名も、先に書かせると科目名だけになりやすいので最後にする。
    private static func request(hasSchedule: Bool) -> String {
        """
        この授業の議事録を書いてください。
        - 要点は5つから8つの箇条書きにし、各行の終わりに根拠の時刻を [分:秒] の形で付ける。
        - 宿題には、\(hasSchedule ? "「\(schedule)」の宿題と、ほかに" : "")先生が出した宿題を、1件ずつ別の行に短く書く。宿題がない日は「なし」と書く。
        - テストは宿題に入れず、「テスト範囲」に日付と範囲を書く。
        - 用語に近い言葉が文字起こしにあれば、用語の書き方に直す。
        - 最後の「題名」には、今日習った内容が分かる日本語の題名を15字以内で1つだけ書く。日付、時限、科目名は書かない。
        - 議事録は1回だけ書く。
        """
    }

    private static let schedule = "日付が決まっている宿題とテスト"

    /// 落とすと困るものから順に書き出させる。質問を先に探させると、1行ずつ調べて考える長さを使い切る。
    private static let thinking = """
        文字起こしを最後まで読んで、次の4つだけを短く書き出します。
        1. 宿題と期限（1件ずつ。なければ「なし」）
        2. 次回の内容
        3. 生徒が先生に聞いたことと、先生の答え（教科書を読む声は入れない。なければ「なし」）
        4. 特に大事なこと（8つまで）

        1. 宿題と期限

        """

    public static func source(lesson: Lesson, transcript: Transcript, headings: [String], words: [String], nextLesson: Day?) -> MinutesSource {
        // 長い授業では、宿題を落としたり、別の宿題の期限を付けたりするので、先に抜き出して見せる
        let notices = ScheduleCheck.upcoming(
            ScheduleCheck.notices(in: passages(lesson: lesson, transcript: transcript, nextLesson: nextLesson)), from: lesson.date)
        return MinutesSource(
            lesson: "\(lesson.date)（\(lesson.date.weekdayName)）\(periodLabel(lesson.period)) \(lesson.subject)",
            title: transcript.hasStudent ? "文字起こし" : "文字起こし（先生と生徒の声が混ざっている）",
            lines: lines(lesson: lesson, transcript: transcript, nextLesson: nextLesson),
            words: Array(words.prefix(200)),
            schedule: notices.map { $0.asks ? "- 宿題（期限: \($0.day)）: \($0.text)" : "- テスト（\($0.day)）: \($0.text)" },
            headings: headings)
    }

    public static func build(_ source: MinutesSource) -> Prompt {
        var parts = text(source)
        if !source.schedule.isEmpty { parts.append("\(schedule):\n" + source.schedule.joined(separator: "\n")) }
        parts.append("見出し:\n" + (source.headings + [SubjectTemplate.title]).map { "## \($0)" }.joined(separator: "\n"))
        parts.append(request(hasSchedule: !source.schedule.isEmpty))
        parts += source.wishes
        return Prompt(system: system, user: parts.joined(separator: "\n\n"), thinking: thinking)
    }

    /// 端末内のモデルに合わせた頼み方
    public static func build(_ source: MinutesSource, for chat: LocalModel.Chat) -> Prompt {
        switch chat {
        case .lfm3: build(source)
        case .bonsai: guided(source)
        }
    }

    // MARK: 見出しごとに書き方を伝える

    private static let guidedSystem = """
        あなたは日本の学校の授業の議事録を作る係です。文字起こしだけを根拠に、自然な日本語の Markdown で議事録を書きます。

        決まり:
        - 指定された見出しを、指定された名前と順番のまま「## 」で書く。前置き、あいさつ、作業の説明は書かない。
        - 文字起こしにない事実は書かない。書くことがない見出しには「なし」とだけ書く。
        - 日本の教科書や授業で使う言葉だけで書く。中国語の言葉は使わない。
        - 文字起こしには聞き間違いがある。文脈と用語から正しい語が分かる時は直して書く。用語に近い言葉があれば、用語の書き方に直す。
        - 「★」が付いた発言は必ず要点に入れる。
        - 数式は「y = ax + b」「3/2」「x²」のように、そのまま読める文字で書く。
        - 時刻は、文字起こしの行の初めにあるものを [12:34] の形で書く。
        """

    /// 標準の見出しの書き方。自分で足した見出しにはない。
    private static let guides: [String: String] = [
        SubjectTemplate.keyPoints: "特に大事なことを5つから8つの箇条書きにし、各行の終わりに根拠の時刻を付ける。",
        SubjectTemplate.flow: "箇条書きにせず、授業の初めから終わりまでを、3つから6つの文を続けて書いてまとめる。",
        "重要語句": "大事な言葉ごとに「- 言葉: 意味」の形で、先生の説明のとおりに書く。",
        "実験・観察": "実験や観察のやり方、結果、分かったことを書く。",
        "公式・法則": "式や法則と、その意味や使い方を書く。",
        "公式・定理": "式や定理と、その意味や使い方を書く。",
        "例題と解き方": "先生が解いた問題ごとに、問題、解き方の順番、答えを書く。",
        "間違えやすい所": "先生が注意した間違いと、正しいやり方を書く。",
        "作品と作者": "作品の名前、作者、先生が話した紹介を書く。",
        "漢字・語句": "先生が読み方や意味を話した言葉を「- 言葉: 読み方や意味」の形で書く。",
        "読み取りのポイント": "場面や登場人物の気持ちなどの読み取りと、その根拠になる言葉を書く。",
        "人物・年号": "人物や年号ごとに「- 名前や年: したことや出来事」の形で書く。",
        "背景と流れ": "出来事の原因、流れ、結果がつながるように書く。",
        "単語・熟語": "授業に出た大事な英語を「- 英語: 日本語の意味」の形で書く。",
        "文法": "文の形、意味、使い方を、先生が出した例文と一緒に書く。",
        "本文のポイント": "教科書の本文の内容と、読む時に気を付けることを書く。",
        "手順・操作": "操作や作業の手順を、順番に書く。",
        "演習": "授業でやった問題や作業と、その答えやこつを書く。",
        SubjectTemplate.questions: "生徒が先生に質問したことを、短いものも全部、質問ごとに「- Q: 質問」の行と「  - A: 先生の答え」の行で書く。",
        SubjectTemplate.exam: "テストの日付と範囲を書く。",
        SubjectTemplate.next: "次の授業でやることと、持ち物を書く。",
        SubjectTemplate.supplement: "授業では話されていないが、理解の助けになる知識を2つか3つ書く。授業の感想やまとめは書かない。",
        SubjectTemplate.title: "今日習った内容が分かる日本語の題名を15字以内で1つだけ書く。日付、時限、科目名は書かない。",
    ]

    /// Bonsai は長い指示も守れるので、見出しごとの書き方を並べて伝える
    private static func guided(_ source: MinutesSource) -> Prompt {
        let headings = source.headings + [SubjectTemplate.title]
        let extra = source.schedule.isEmpty ? "" : "「\(schedule)」にない宿題も、"
        let homework = "先生が出した宿題を、\(extra)1件ずつ別の行に「- [ ] 内容（期限: YYYY-MM-DD）」の形で短く書く。日付は文字起こしの（ ）の中のものを使い、期限が分からない時は「（期限: 不明）」と書く。テストは入れない。"
        let ways = headings.compactMap { heading -> String? in
            let way = heading == SubjectTemplate.homework ? homework : guides[heading]
            return way.map { "- \(heading): \($0)" }
        }
        var parts = text(source)
        if !source.schedule.isEmpty { parts.append("\(schedule):\n" + source.schedule.joined(separator: "\n")) }
        parts.append("見出し:\n" + headings.map { "## \($0)" }.joined(separator: "\n"))
        parts.append("この授業の議事録を1回だけ書いてください。見出しごとの書き方は次のとおりです。\n" + (ways + requests(for: source.lines) + source.wishes.map { "- " + $0 }).joined(separator: "\n"))
        return Prompt(system: guidedSystem, user: parts.joined(separator: "\n\n"))
    }

    private static func text(_ source: MinutesSource) -> [String] {
        var parts = ["授業: \(source.lesson)", "\(source.title):\n" + source.lines.joined(separator: "\n")]
        if !source.words.isEmpty { parts.append("用語: " + source.words.joined(separator: "、")) }
        return parts
    }

    // MARK: 分けて読ませる

    private static let extractSystem = """
        あなたは授業の議事録を作る係です。文字起こしが長いので、いくつかに分けて読んでいます。今はその中の1つを読んで、後で全部を合わせて議事録を書くのに必要なことを書き出します。

        決まり:
        - 文字起こしにない事実は書かない。
        - 文字起こしには聞き間違いがある。文脈と用語から正しい語が分かる時は直して書く。
        - 数式は「y = ax + b」「3/2」「x²」のように、そのまま読める文字で書く。
        - 前置きとまとめは書かない。
        """

    /// 一度に送れない AI に、分けた 1 つを読ませて、議事録に必要なことを length 字くらいで書き出させる。
    /// 字数で頼むと 2 倍も書くので、行数で頼む。宿題なども行数に入れると、減らし方を考えるのに時間を使いすぎる。
    static func extract(_ source: MinutesSource, length: Int) -> Prompt {
        let request = """
            この部分に出てきたことを、話の順に箇条書きで書き出してください。
            - 習った内容は、\(max(length / 90, 5))行までにまとめる。質問と、宿題などの行は数えない。
            - 理由、例、式、数字も、先生が言ったとおりに書く。教科書を読み上げている所は、全部を合わせて3行までのあらすじにする。
            - 言葉の意味は、先生が説明した時だけ、その説明のとおりに書く。用語も、説明していなければ、意味を書かない。
            - 生徒が先生に質問した時は、短い質問も、先生の答えと合わせて「Q: 質問 A: 答え」と1行に書く。教科書の中の会話は質問ではない。
            - 先生が宿題、持ち物、テスト、次回のことを話した時は、日付、ページ、語句、回数も入れて、1件ずつ別の行に必ず書く。話していなければ、何も書かない。
            - 「★」が付いた発言は、行の初めに「★」を付けて必ず書く。
            - 各行の終わりに、根拠の時刻を [分:秒] の形で付ける。
            """
        return Prompt(system: extractSystem, user: (text(source) + [request]).joined(separator: "\n\n"))
    }

    /// 同じ話者が1分ほどの間に話したこと
    public struct Passage: Equatable {
        public var start: Double
        public var speaker: Speaker
        /// 「来週の月曜日」などの後ろに日付を書き足してある
        public var text: String
        /// 録音中に付けた印
        public var marks: Set<Mark.Kind> = []
    }

    public static func passages(lesson: Lesson, transcript: Transcript, nextLesson: Day?) -> [Passage] {
        let utterances = transcript.spoken.filter { !$0.text.isEmpty }
        var marked: [UUID: Set<Mark.Kind>] = [:]
        for mark in lesson.marks {
            if let id = utterances.last(where: { $0.start <= mark.time })?.id { marked[id, default: []].insert(mark.kind) }
        }
        var passages: [Passage] = []
        for utterance in utterances {
            let marks = marked[utterance.id] ?? []
            if let last = passages.last, last.speaker == utterance.speaker, marks.isEmpty, utterance.start - last.start < 60 {
                passages[passages.count - 1].text += utterance.text
            } else {
                let text = (marks.isEmpty ? "" : "★") + utterance.text
                passages.append(Passage(start: utterance.start, speaker: utterance.speaker, text: text, marks: marks))
            }
        }
        return passages.map { passage in
            var passage = passage
            passage.text = DateAnnotator.annotate(PlainMath.fractions(in: passage.text), on: lesson.date, nextLesson: nextLesson)
            return passage
        }
    }

    /// 話す人を切り替えていない授業では、生徒の声も「先生」になっているので、話した人を書かない。
    public static func lines(lesson: Lesson, transcript: Transcript, nextLesson: Day?) -> [String] {
        passages(lesson: lesson, transcript: transcript, nextLesson: nextLesson).map { passage in
            let kinds = Mark.Kind.allCases.filter { $0 != .important && passage.marks.contains($0) }.map(\.label)
            let text = kinds.isEmpty ? passage.text : passage.text.replacingOccurrences(of: "★", with: "★（\(kinds.joined(separator: "、"))）")
            return "[\(Clock.text(passage.start))] \(transcript.hasStudent ? "\(passage.speaker.label): " : "")\(text)"
        }
    }

    /// 印の種類ごとの、書いてほしいこと
    private static func requests(for lines: [String]) -> [String] {
        let ways: [Mark.Kind: String] = [
            .exam: "テストに出ると先生が言った所です。要点と、テスト範囲の両方に入れてください。",
            .homework: "先生が宿題を出した所です。宿題に入れてください。",
            .unclear: "生徒が聞いて分からなかった所です。AIの補足で、やさしい言葉で説明し直してください。",
        ]
        let marked = lines.compactMap { line in line.firstMatch(of: #/★（([^）]*)）/#).map { String($0.1) } }
        return Mark.Kind.allCases.compactMap { kind -> String? in
            guard let way = ways[kind], marked.contains(where: { $0.contains(kind.label) }) else { return nil }
            return "- 「★（\(kind.label)）」が付いた発言は、\(way)"
        }
    }
}
