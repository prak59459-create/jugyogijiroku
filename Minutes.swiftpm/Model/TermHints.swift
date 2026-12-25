import Foundation
import MinutesCore
import MinutesEngine
import MinutesTyping

/// アプリのキーボードに出す、今の科目の用語。辞書に入れた言葉と、一問一答の答えから作る。
@MainActor
final class TermHints {
    private unowned let model: AppModel
    /// 前に作った時の科目と言葉
    private var key: [String] = []
    /// 言葉の読み
    private var readings: [String: String] = [:]
    private var task: Task<Void, Never>?

    init(model: AppModel) { self.model = model }

    /// 入力欄を選んだ時に、今の科目の用語にする
    func refresh() {
        let subject = model.currentSubject ?? ""
        let entries = model.settings.glossary.entries(for: subject)
        let known: [String: String] = Dictionary(entries.compactMap { entry -> (String, String)? in
            // 聞き間違いの例がひらがなだけなら、その言葉の読みになる
            guard let reading = entry.misheard.first(where: { !$0.isEmpty && $0.allSatisfy(TermHints.isKana) }) else { return nil }
            return (entry.word, TermHints.hiragana(reading))
        }) { first, _ in first }
        let cards = model.study.data.cards.values.filter { subject.isEmpty || $0.subject == subject }
        // 新しい授業のカードから先に使う
        let answers = cards.sorted { $0.minutesId > $1.minutesId }.flatMap { [$0.front, $0.back] }.filter { $0.count <= 12 && !$0.contains(" ") }
        let words = TermHints.unique(entries.map(\.word) + answers)
        guard key != [subject] + words else { return }
        key = [subject] + words
        task?.cancel()
        let old = readings
        task = Task { [weak self] in
            let made = await Task.detached(priority: .userInitiated) { () -> [String: String] in
                var result = old
                for word in words where result[word] == nil { result[word] = known[word] ?? Reading.hiragana(word) }
                return result
            }.value
            guard let self, !Task.isCancelled else { return }
            self.readings = made
            AppKeyboard.shared.terms = words.compactMap { word -> TypingMemory.Word? in
                // かなのままの言葉は、打てばそのまま出る
                guard let reading = made[word], reading.count > 1, reading != word, reading.allSatisfy(TermHints.isKana) else { return nil }
                return TypingMemory.Word(reading: reading, text: word)
            }
        }
    }

    /// 同じ言葉を 1 つにして、先の 400 個だけにする
    private static func unique(_ words: [String]) -> [String] {
        var seen: Set<String> = []
        return Array(words.filter { $0.count > 1 && seen.insert($0).inserted }.prefix(400))
    }

    nonisolated static func isKana(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { (0x3041...0x3096).contains($0.value) || (0x30A1...0x30FA).contains($0.value) || $0.value == 0x30FC }
    }

    /// カタカナをひらがなにする。キーボードの読みは、ひらがなでそろっている。
    nonisolated static func hiragana(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            let isKatakana = (0x30A1...0x30F6).contains(scalar.value)
            result.append(isKatakana ? Unicode.Scalar(scalar.value - 0x60) ?? scalar : scalar)
        }
        return String(result)
    }
}
