import Foundation

/// 議事録の「宿題」の欄と宿題一覧を揃える
public enum HomeworkExtractor {
    public struct Item: Equatable {
        public var text: String
        public var due: Day?
        public var done: Bool
    }

    public static func items(in body: String) -> [Item] {
        MinutesText.sections(of: body).filter { $0.heading == SubjectTemplate.homework }.flatMap(\.lines).compactMap(item)
    }

    public static func item(_ line: String) -> Item? {
        guard let match = line.wholeMatch(of: #/\s*[-*・]\s*(?:\[([ xX])\])?\s*(.+)/#) else { return nil }
        var text = NoteLine(String(match.2)).text
        let due = text.firstMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}/#).flatMap { Day(String($0.0)) }
        // 日付は別に持つので、内容から外す。太字の記号も一覧ではいらない。
        text = text.replacing("**", with: "").replacing(#/[（(]\s*期限[:：]?[^）)]*[）)]/#, with: "")
        text = text.replacing(#/(?:期限|締め?切り?|日付)\s*[:：]\s*(?:[0-9]{4}-[0-9]{2}-[0-9]{2}|不明)(?:\s*[（(][^）)]*[）)])?/#, with: "")
        // 「（来週の月曜日：2027-04-19）」のように、言い方と並べて書くこともある
        text = text.replacing(#/[（(\[][^（()）\[\]]{0,12}[0-9]{4}-[0-9]{2}-[0-9]{2}[^（()）\[\]]{0,4}[）)\]]/#, with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " 　。、\t"))
        guard !text.isEmpty, text != "なし", text != "特になし" else { return nil }
        return Item(text: text, due: due, done: match.1.map { $0 != " " } ?? false)
    }

    /// 「来週の月曜日に集める」のように、いつ出すかだけで、何をするかが書いていない
    static func isOnlyDeadline(_ text: String) -> Bool {
        let when = #/来週|再来週|今週|翌週|次回|次の|授業|明日|あさって|[月火水木金土日]曜日?|[0-9]{1,2}月|[0-9]{1,2}日|[0-9]{1,2}\/[0-9]{1,2}/#
        let act = #/集め(?:る|ます)?|回収|提出|出(?:す|します)|締め?切り?|期限|(?:する|します)|まで|[のにはをが、。:：\s]/#
        let rest: String = text.replacing(when, with: "").replacing(act, with: "")
        return rest.isEmpty
    }

    /// 同じ議事録の同じ内容なら、何度作り直しても同じ id になる
    public static func id(minutesId: String, text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let hex = String(hash, radix: 16)
        return "\(prefix(minutesId))\(String(repeating: "0", count: 16 - hex.count))\(hex)"
    }

    private static func prefix(_ minutesId: String) -> String { "\(minutesId.prefix(40))-hw-" }

    /// 議事録に合わせて追加・更新する宿題と、消す宿題の id
    static func reconcile(_ minutes: Minutes, with existing: [Homework]) -> (save: [Homework], remove: [String]) {
        var save: [Homework] = []
        var ids = Set<String>()
        for item in items(in: minutes.body) {
            let id = HomeworkExtractor.id(minutesId: minutes.id, text: item.text)
            guard ids.insert(id).inserted else { continue }
            if var homework = existing.first(where: { $0.id == id }) {
                guard homework.subject != minutes.subject || (item.due != nil && homework.due != item.due) else { continue }
                homework.subject = minutes.subject
                homework.due = item.due ?? homework.due
                save.append(homework)
            } else {
                save.append(Homework(id: id, minutesId: minutes.id, subject: minutes.subject, text: item.text, due: item.due, done: item.done))
            }
        }
        // 終わった宿題と、手で足した宿題は残す
        let own = prefix(minutes.id)
        let remove = existing.filter { $0.id.hasPrefix(own) && !ids.contains($0.id) && !$0.done }.map(\.id)
        return (save, remove)
    }
}
