import Foundation
import MinutesCore

/// 議事録を書き直させたり、何回分かをまとめたりする
extension AppModel {
    enum MinutesFailure: LocalizedError {
        case empty

        var errorDescription: String? { "AI の答えが空でした。もう一度試してください。" }
    }

    /// 見出しの所だけを、頼んだとおりに書き直させる。書き直す前の本文を返す（元に戻すため）。
    public func rewrite(_ heading: String, in id: String, request: String, engine: SummaryEngine?) async throws -> String {
        guard let minutes = library.minutes[id] else { throw MinutesFailure.empty }
        let lines = MinutesText.sections(of: minutes.body).first { $0.heading == heading }?.lines ?? []
        let utterances = lessons.transcript(id)?.utterances ?? []
        // 書き直す所に関係する発言だけを読ませる
        var sources: [Utterance] = []
        for line in lines {
            for utterance in SourceFinder.sources(for: line, in: utterances, limit: 2) where !sources.contains(utterance) { sources.append(utterance) }
        }
        let passages = sources.sorted { $0.start < $1.start }.prefix(40).map { "[\(Clock.text($0.start))] \($0.text)" }
        let prompt = MinutesDigest.rewritePrompt(heading: heading, lines: lines, request: request, subject: minutes.subject, passages: Array(passages))
        let new = MinutesDigest.rewritten(try await processor.ask(prompt, limit: 1500, engine: engine))
        guard !new.isEmpty, var latest = library.minutes[id] else { throw MinutesFailure.empty }
        let old = latest.body
        latest.body = MinutesText.replacing(heading, with: new, in: latest.body)
        try library.save(latest, addingAILines: Set(new.map(MinutesText.lineKey)))
        return old
    }

    /// 書き直す前に戻す
    public func restore(_ id: String, body: String) {
        guard var minutes = library.minutes[id] else { return }
        minutes.body = body
        attempt { try library.save(minutes) }
    }

    /// 選んだ議事録から、単元のまとめを作り、その id を返す
    public func makeUnitSummary(of ids: [String], unit: String, engine: SummaryEngine?) async throws -> String {
        let chosen = ids.compactMap { library.minutes[$0] }.filter { !MinutesDigest.isDigest($0.id) }.sorted { $0.date < $1.date }
        guard let last = chosen.last else { throw MinutesFailure.empty }
        let counts = Dictionary(grouping: chosen, by: \.subject).mapValues(\.count)
        let subject = counts.max { $0.value < $1.value }?.key ?? last.subject
        let output = try await processor.ask(MinutesDigest.unitPrompt(chosen, unit: unit, subject: subject), limit: 2000, engine: engine)
        guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw MinutesFailure.empty }
        let list = chosen.map { "- \($0.date.label) \(periodLabel($0.period)) \($0.title)" }.joined(separator: "\n")
        let id = MinutesDigest.unitPrefix + UUID().uuidString.lowercased()
        let body = MinutesText.tidy(output) + "\n\n## もとの授業\n\n" + list
        try library.save(Minutes(id: id, date: last.date, period: nil, subject: subject, title: "\(unit)のまとめ", body: body), byAI: true)
        Journal.write("単元のまとめを作った: \(chosen.count)回分")
        return id
    }

    /// 今週の月曜から日曜までの議事録を、科目ごとにまとめる
    public func makeWeekSummary(engine: SummaryEngine?, today: Day = Day()) async throws -> String {
        let monday = today.adding(-((today.weekday + 5) % 7)), sunday = monday.adding(6)
        let week = library.minutes.values.filter { $0.date >= monday && $0.date <= sunday && !MinutesDigest.isDigest($0.id) }
        guard !week.isEmpty else { throw MinutesFailure.empty }
        var sections: [MinutesText.Section] = []
        let order = settings.subjects
        let subjects = Set(week.map(\.subject)).sorted { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }
        for subject in subjects {
            let minutes = week.filter { $0.subject == subject }.sorted { $0.date < $1.date }
            let output = try await processor.ask(MinutesDigest.weekPrompt(minutes, subject: subject), limit: 600, engine: engine)
            sections.append(MinutesText.Section(heading: subject, lines: MinutesDigest.rewritten(output)))
        }
        let id = MinutesDigest.weekPrefix + monday.description
        let body = MinutesText.body(from: sections)
        try library.save(Minutes(id: id, date: today, period: nil, subject: "全科目", title: "\(monday.label)からの週のまとめ", body: body), byAI: true)
        return id
    }

    /// 今週のまとめが、もうあるか
    public func hasWeekSummary(today: Day = Day()) -> Bool {
        library.minutes[MinutesDigest.weekPrefix + today.adding(-((today.weekday + 5) % 7)).description] != nil
    }

    /// 比べるために書いた議事録を使う
    public func useAlternative(_ id: String) {
        guard let alternative = lessons.alternative(id), var minutes = library.minutes[id] else { return }
        minutes.title = alternative.title
        minutes.body = MinutesText.settingMemo(MinutesText.memo(in: minutes.body), in: alternative.body)
        attempt {
            try library.save(minutes, byAI: true)
            try lessons.save(alternative: nil, for: id)
        }
    }
}
