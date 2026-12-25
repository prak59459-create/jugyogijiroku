import Foundation

/// 録音の初めと終わりに入った、休み時間の会話を見分ける
public enum ClassTime {
    /// 授業の始まりと終わり（録音の始めからの秒数）。scheduled は、時間割の始まりと終わりで、録音より前や後のこともある。
    public static func range(in utterances: [Utterance], length: Double, scheduled: ClosedRange<Double>?) -> ClosedRange<Double> {
        let first = scheduled.map { $0.lowerBound - 300 } ?? 0
        // 途中から録った時に、「実験を始めます」などを授業の始まりにしない
        let latest = scheduled.map { max($0.lowerBound + 300, 60) } ?? 120
        let greeting = utterances.first { $0.start >= first && $0.start <= latest && opens($0.text) }
        // あいさつがなければ、チャイムの 1 分前から授業と考える
        let start = greeting?.start ?? max((scheduled?.lowerBound ?? 0) - 60, 0)

        let bell = min(scheduled?.upperBound ?? length, length)
        var end = scheduled.map { min($0.upperBound + 120, length) } ?? length
        if let last = utterances.last(where: { $0.start > start && closes($0.text, isNear: $0.start >= bell - 240, isLate: $0.start >= bell - 900) }) {
            // 終わりのあいさつの後に、思い出して話すことがある
            let after = utterances.last { $0.start > last.start && $0.start < last.end + 180 && isNotice($0.text) }
            end = max(last.end, after?.end ?? 0)
        }
        return start...max(start, end)
    }

    private static func opens(_ text: String) -> Bool {
        text.contains(#/起立|気をつけ|着席|(?:授業|それでは|それじゃ|じゃあ|では|はい).{0,8}(?:始め|はじめ)(?:ます|ましょう|よう|るよ)/#)
    }

    /// isNear は、終わりの時刻に近い時。遠い時は、授業を終える時にしか言わない言葉だけを見る。
    private static func closes(_ text: String, isNear: Bool, isLate: Bool) -> Bool {
        if isLate, text.contains(#/起立|ありがとうございました|(?:今日|授業|本日).{0,6}(?:ここまで|これで|以上|終わ)/#) { return true }
        return isNear && text.contains(#/終わります|終わりにし|終わりましょう|ここまでにし/#)
    }

    private static func isNotice(_ text: String) -> Bool {
        text.contains(#/宿題|課題|提出|テスト|試験|持ってき|持ち物|次回|次の授業|忘れ/#)
    }

    /// 休み時間の会話に印を付ける。marks は、利用者が印を付けた時刻で、そこは残す。
    public static func mark(_ utterances: [Utterance], length: Double, scheduled: ClosedRange<Double>?, marks: [Double]) -> [Utterance] {
        let range = range(in: utterances, length: length, scheduled: scheduled)
        let marked = Set(marks.compactMap { mark in utterances.last { $0.start <= mark }?.id })
        func isOutside(_ utterance: Utterance) -> Bool {
            !marked.contains(utterance.id) && (utterance.end <= range.lowerBound || utterance.start >= range.upperBound)
        }
        let all = utterances.reduce(0) { $0 + $1.text.count }
        let outside = utterances.filter(isOutside).reduce(0) { $0 + $1.text.count }
        // 半分近くが外れる時は、時間割の時刻が合っていないと考えて、何もしない
        guard outside * 5 <= all * 2 else { return utterances }
        return utterances.map { utterance in
            var utterance = utterance
            if isOutside(utterance) { utterance.aside = true }
            return utterance
        }
    }
}
