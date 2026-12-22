import Foundation

struct Prompt: Equatable {
    var system: String
    var user: String
    /// 考える時の書き出し。何を考えるかを決めておかないと、小さいモデルは授業を最後まで読む前に考える長さを使い切る。
    var thinking = ""
}

enum PromptBuilder {
    static let system = """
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
    private static let request = """
        この授業の議事録を書いてください。
        - 要点は5つから8つの箇条書きにし、各行の終わりに根拠の時刻を [分:秒] の形で付ける。
        - 宿題には、先生が出した宿題だけを、1件ずつ別の行に書く。宿題がない日は「なし」と書く。テストは宿題に入れず、「テスト範囲」に日付と範囲を書く。
        - 用語に近い言葉が文字起こしにあれば、用語の書き方に直す。
        - 最後の「題名」には、今日習った内容が分かる題名を15字以内で1つだけ書く。日付、時限、科目名は書かない。
        - 議事録は1回だけ書く。
        """

    private static let thinking = """
        文字起こしを最後まで読んで、次の5つだけを短く書き出します。
        1. 生徒の質問と先生の答え（なければ「なし」）
        2. 特に大事なこと（8つまで）
        3. 宿題と期限（1件ずつ。なければ「なし」）
        4. テストの日付と範囲（宿題とは別）
        5. 次回の内容

        1. 生徒の質問と先生の答え

        """

    static func build(lesson: Lesson, transcript: Transcript, headings: [String], words: [String], nextLesson: Day?) -> Prompt {
        var parts = ["授業: \(lesson.date)（\(lesson.date.weekdayName)）\(periodLabel(lesson.period)) \(lesson.subject)"]
        parts.append("文字起こし:\n" + lines(lesson: lesson, transcript: transcript, nextLesson: nextLesson).joined(separator: "\n"))
        if !words.isEmpty { parts.append("用語: " + words.prefix(200).joined(separator: "、")) }
        parts.append("見出し:\n" + (headings + [SubjectTemplate.title]).map { "## \($0)" }.joined(separator: "\n"))
        parts.append(request)
        return Prompt(system: system, user: parts.joined(separator: "\n\n"), thinking: thinking)
    }

    /// 同じ話者の発言を1分ほどずつまとめる
    static func lines(lesson: Lesson, transcript: Transcript, nextLesson: Day?) -> [String] {
        let utterances = transcript.utterances.filter { !$0.text.isEmpty }
        let marked = Set(lesson.marks.compactMap { mark in utterances.last { $0.start <= mark }?.id })
        var lines: [(start: Double, speaker: Speaker, text: String)] = []
        for utterance in utterances {
            let star = marked.contains(utterance.id)
            if let last = lines.last, last.speaker == utterance.speaker, !star, utterance.start - last.start < 60 {
                lines[lines.count - 1].text += utterance.text
            } else {
                lines.append((utterance.start, utterance.speaker, (star ? "★" : "") + utterance.text))
            }
        }
        return lines.map { line in
            let text = DateAnnotator.annotate(PlainMath.fractions(in: line.text), on: lesson.date, nextLesson: nextLesson)
            return "[\(Clock.text(line.start))] \(line.speaker.label): \(text)"
        }
    }
}
