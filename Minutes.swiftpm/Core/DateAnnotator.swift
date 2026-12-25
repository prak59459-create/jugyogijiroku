import Foundation

/// 「来週の月曜日」のような言い方の後ろに実際の日付を書き足す。
/// 小さいモデルは曜日の計算を間違えるので、宿題の締切は先に計算しておく。
enum DateAnnotator {
    /// 締切や予定の話をしている行だけを対象にする。歴史の日付などには書き足さない。
    static func isAboutSchedule(_ text: String) -> Bool {
        text.contains(#/まで|宿題|課題|提出|締め?切|集め|出して|持って|テスト|レポート|プリント|ワーク|発表|次回|予定/#)
    }

    static func annotate(_ text: String, on day: Day, nextLesson: Day? = nil) -> String {
        guard isAboutSchedule(text) else { return text }
        var text = text
        text = text.replacing(#/(先週|今週|再来週|来週|毎週)?の?([月火水木金土日])曜(?:日(?!（)|(?![日（]))/#) { match -> String in
            let original = String(match.0)
            guard let weekday = Day.weekdayNames.firstIndex(of: String(match.2)) else { return original }
            // 週は月曜から数える
            let offset = (weekday + 6) % 7
            let monday = day.adding(-((day.weekday + 5) % 7))
            let target: Day
            switch match.1 {
            case "今週": target = monday.adding(offset)
            case "来週": target = monday.adding(7 + offset)
            case "再来週": target = monday.adding(14 + offset)
            case nil:
                let same = monday.adding(offset)
                target = same > day ? same : same.adding(7)
            default: return original
            }
            return "\(original)（\(target)）"
        }
        text = text.replacing(#/(年)?([0-9０-９]{1,2})月([0-9０-９]{1,2})日(?!（)/#) { match -> String in
            let original = String(match.0)
            guard match.1 == nil, let month = number(match.2), let date = number(match.3) else { return original }
            // 年をまたぐ予定（12月に「1月10日まで」など）は翌年として読む
            let candidates = [day.year, day.year + 1].compactMap { Day(String(format: "%04d-%02d-%02d", $0, month, date)) }
            guard let target = candidates.first(where: { day.days(until: $0) > -180 }) else { return original }
            return "\(original)（\(target)）"
        }
        // 「8日に集めたノート」のような、済んだ話には書き足さない
        text = text.replacing(#/(月)?([0-9０-９]{1,2})日(?=まで|に[^。た0-9０-９]{0,12}(?:集め(?!た)|提出(?!した)|出し(?!た)|テスト|持って))/#) { match -> String in
            let original = String(match.0)
            guard match.1 == nil, let date = number(match.2),
                  let target = (0...62).lazy.map({ day.adding($0) }).first(where: { $0.day == date }) else { return original }
            return "\(original)（\(target)）"
        }
        text = text.replacing(#/(しあさって|明々後日|明後日|あさって|明日|あした)(?!（)/#) { match -> String in
            let days = ["しあさって": 3, "明々後日": 3, "明後日": 2, "あさって": 2][String(match.1)] ?? 1
            return "\(match.0)（\(day.adding(days))）"
        }
        if let nextLesson {
            text = text.replacing(#/(次の授業|次の時間|次回)(?=まで)/#) { match -> String in "\(match.0)（\(nextLesson)）" }
        }
        return text
    }

    private static func number(_ text: Substring) -> Int? {
        Int(String(text).applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? "")
    }
}
