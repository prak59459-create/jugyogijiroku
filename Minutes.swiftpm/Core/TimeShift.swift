import Foundation
import MinutesEngine

/// 録音の前や後ろを切り取った時や、前に足した時に、印や文字起こしの時刻をそろえる
public struct TimeShift: Equatable, Sendable {
    /// 変わった後の録音の始まりと終わり（変わる前の録音での秒数）。前に足した時は、始まりがマイナスになる。
    public var start: Double
    public var end = Double.infinity

    public init(start: Double, end: Double = Double.infinity) {
        self.start = start
        self.end = end
    }

    /// 変わった後の録音での時刻。切り取った所なら nil。
    public func moved(_ time: Double) -> Double? {
        time >= start && time <= end ? time - start : nil
    }

    public func applied(to lesson: Lesson) -> Lesson {
        var lesson = lesson
        lesson.marks = lesson.marks.compactMap { mark in moved(mark.time).map { Mark($0, mark.kind) } }
        let first = lesson.speakerChanges.last { $0.time < start }
        lesson.speakerChanges = lesson.speakerChanges.compactMap { change in
            moved(change.time).map { Lesson.SpeakerChange(time: $0, speaker: change.speaker) }
        }
        // 切り取った所で切り替えていたら、始めからその人の声になる
        if let first, first.speaker != .teacher, lesson.speakerChanges.first?.time != 0 {
            lesson.speakerChanges.insert(Lesson.SpeakerChange(time: 0, speaker: first.speaker), at: 0)
        }
        lesson.duration = max(min(lesson.duration, end) - start, 0)
        lesson.startedAt = lesson.startedAt.addingTimeInterval(start)
        if lesson.endedAt != nil { lesson.endedAt = lesson.startedAt.addingTimeInterval(lesson.duration) }
        return lesson
    }

    public func applied(to transcript: Transcript) -> Transcript {
        var transcript = transcript
        transcript.utterances = transcript.utterances.compactMap { utterance in
            guard utterance.end > start, utterance.start < end else { return nil }
            var utterance = utterance
            utterance.start = max(utterance.start - start, 0)
            utterance.end = min(utterance.end, end) - start
            return utterance
        }
        return transcript
    }

    /// 議事録の行の [分:秒] を直す。切り取った所の時刻は消す。
    public func applied(to line: String) -> String {
        let mark = #/[\[【［]\s*[0-9]{1,3}:[0-5][0-9](?:\s*[-–〜~]\s*[0-9]{1,3}:[0-5][0-9])?\s*[\]】］]/#
        return line.replacing(mark) { (match: Regex<Substring>.Match) -> String in
            var isLost = false
            let text = String(match.output).replacing(#/[0-9]{1,3}:[0-5][0-9]/#) { (time: Regex<Substring>.Match) -> String in
                guard let seconds = Clock.seconds(time.output).flatMap(moved) else {
                    isLost = true
                    return ""
                }
                return Clock.text(seconds)
            }
            return isLost ? "" : text
        }
    }
}
