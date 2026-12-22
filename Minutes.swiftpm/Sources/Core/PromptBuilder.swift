import Foundation

struct Prompt: Equatable {
    var system: String
    var user: String
}

enum PromptBuilder {
    static let system = """
        あなたは授業の議事録を作る係です。文字起こしだけを根拠に、日本語の Markdown で議事録を書きます。

        決まり:
        - 指定された見出しを、指定された名前と順番のまま「## 」で書く。前置き、あいさつ、作業の説明は書かない。
        - 要点は箇条書き、授業の流れは短い文章で書く。
        - 要点の各行の終わりに、根拠の時刻を [分:秒] の形で付ける。
        - 文字起こしにない事実は書かない。書くことがない見出しには「なし」とだけ書く。
        - 文字起こしには聞き間違いがある。文脈と用語から正しい語が分かる時は直して書く。
        - 「★」が付いた発言は必ず要点に入れる。
        - 質疑応答は、生徒の質問ごとに「- Q: 質問」の行と「  - A: 答え」の行を書く。
        - 宿題は1件1行で「- [ ] 内容（期限: YYYY-MM-DD）」と書く。日付は文字起こしの（ ）の中のものを使う。期限が分からない時は「（期限: 不明）」と書く。
        - AIの補足には、授業で話されていない補足説明を2つか3つ書く。
        - 考える時は、聞き間違い、★の発言、質問、宿題と日付だけを短く確かめる。考えの中に議事録の下書きは書かない。
        """

    /// 小さいモデルは長い文字起こしの前に書いた指示を忘れやすいので、間違えやすいことは最後に書く。
    /// 題名も、先に書かせると科目名だけになりやすいので最後にする。
    private static let request = """
        この授業の議事録を書いてください。
        - 宿題には、先生が出した宿題だけを書く。テストは宿題に入れず、「テスト範囲」に日付と範囲を書く。
        - 用語に近い言葉が文字起こしにあれば、用語の書き方に直す。
        - 最後の「題名」には、今日習った内容が分かる題名を15字以内で1つだけ書く。日付、時限、科目名は書かない。
        - 議事録は1回だけ書く。
        """

    static func build(lesson: Lesson, transcript: Transcript, headings: [String], words: [String], nextLesson: Day?) -> Prompt {
        var parts = ["授業: \(lesson.date)（\(lesson.date.weekdayName)）\(periodLabel(lesson.period)) \(lesson.subject)"]
        parts.append("文字起こし:\n" + lines(lesson: lesson, transcript: transcript, nextLesson: nextLesson).joined(separator: "\n"))
        if !words.isEmpty { parts.append("用語: " + words.prefix(200).joined(separator: "、")) }
        parts.append("見出し:\n" + (headings + [SubjectTemplate.title]).map { "## \($0)" }.joined(separator: "\n"))
        parts.append(request)
        return Prompt(system: system, user: parts.joined(separator: "\n\n"))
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
            let text = DateAnnotator.annotate(line.text, on: lesson.date, nextLesson: nextLesson)
            return "[\(Clock.text(line.start))] \(line.speaker.label): \(text)"
        }
    }
}
