import Foundation
import MinutesEngine

/// 専門用語の辞書。聞き間違いを正しい語に直し、認識と要約の手がかりにも使う。
public struct GlossaryEntry: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var word: String
    /// 聞き間違いの例（「屈折」に対する「靴説」など）
    public var misheard: [String] = []
    /// 空なら全科目で使う
    public var subject = ""

    public init(id: UUID = UUID(), word: String, misheard: [String] = [], subject: String = "") {
        self.id = id
        self.word = word
        self.misheard = misheard
        self.subject = subject
    }
}

public struct Glossary: Codable, Equatable {
    public var entries: [GlossaryEntry] = []

    public init(entries: [GlossaryEntry] = []) {
        self.entries = entries
    }

    public func entries(for subject: String) -> [GlossaryEntry] {
        entries.filter { !$0.word.isEmpty && ($0.subject.isEmpty || $0.subject == subject) }
    }

    public func words(for subject: String) -> [String] {
        entries(for: subject).map(\.word)
    }

    /// 文字起こしのモデルに渡す用語。かなや英字で書かれた聞き間違いは、用語の読みとして使う。
    /// learned は、先生ごとに覚えた、よく使う言葉。
    public func hints(for subject: String, learned: [String] = []) -> [HaasVocabulary.Word] {
        let known: [HaasVocabulary.Word] = entries(for: subject).map { entry in
            .init(written: entry.word, readings: entry.misheard.filter { $0.wholeMatch(of: #/[\p{Script=Hiragana}\p{Script=Katakana}ー・A-Za-z ]+/#) != nil })
        }
        let words = Set(known.map(\.written))
        return known + learned.filter { !words.contains($0) }.map { HaasVocabulary.Word(written: $0) }
    }

    public func correct(_ text: String, subject: String) -> String {
        let pairs = entries(for: subject).flatMap { entry in
            entry.misheard.filter { !$0.isEmpty && $0 != entry.word }.map { (wrong: $0, word: entry.word) }
        }
        // 長い語を先に直し、短い語が一部だけ置き換えるのを防ぐ
        return pairs.sorted { $0.wrong.count > $1.wrong.count }.reduce(text) { result, pair in
            result.replacingOccurrences(of: pair.wrong, with: pair.word)
        }
    }
}
