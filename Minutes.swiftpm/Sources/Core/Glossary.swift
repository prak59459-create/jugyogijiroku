import Foundation

/// 専門用語の辞書。聞き間違いを正しい語に直し、認識と要約の手がかりにも使う。
struct GlossaryEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    var word: String
    /// 聞き間違いの例（「屈折」に対する「靴説」など）
    var misheard: [String] = []
    /// 空なら全科目で使う
    var subject = ""
}

struct Glossary: Codable, Equatable {
    var entries: [GlossaryEntry] = []

    func entries(for subject: String) -> [GlossaryEntry] {
        entries.filter { !$0.word.isEmpty && ($0.subject.isEmpty || $0.subject == subject) }
    }

    func words(for subject: String) -> [String] {
        entries(for: subject).map(\.word)
    }

    /// 文字起こしのモデルに渡す用語。かなや英字で書かれた聞き間違いは、用語の読みとして使う。
    /// learned は、先生ごとに覚えた、よく使う言葉。
    func hints(for subject: String, learned: [String] = []) -> [HaasVocabulary.Word] {
        let known: [HaasVocabulary.Word] = entries(for: subject).map { entry in
            .init(written: entry.word, readings: entry.misheard.filter { $0.wholeMatch(of: #/[\p{Script=Hiragana}\p{Script=Katakana}ー・A-Za-z ]+/#) != nil })
        }
        let words = Set(known.map(\.written))
        return known + learned.filter { !words.contains($0) }.map { HaasVocabulary.Word(written: $0) }
    }

    func correct(_ text: String, subject: String) -> String {
        let pairs = entries(for: subject).flatMap { entry in
            entry.misheard.filter { !$0.isEmpty && $0 != entry.word }.map { (wrong: $0, word: entry.word) }
        }
        // 長い語を先に直し、短い語が一部だけ置き換えるのを防ぐ
        return pairs.sorted { $0.wrong.count > $1.wrong.count }.reduce(text) { result, pair in
            result.replacingOccurrences(of: pair.wrong, with: pair.word)
        }
    }
}
