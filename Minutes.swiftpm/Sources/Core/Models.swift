import Foundation

/// 議事録1件。id 以外はサーバーの Minutes と同じ形。
struct Minutes: Identifiable, Hashable, Codable {
    var id = UUID().uuidString.lowercased()
    var date: Day
    var period: Int?
    var subject: String
    var title: String
    var body: String
    var conflictOf: String?

    // id はファイル名や URL で別に持つ
    private enum CodingKeys: String, CodingKey {
        case date, period, subject, title, body, conflictOf
    }
}

/// 宿題1件。id 以外はサーバーの Homework と同じ形。
struct Homework: Identifiable, Hashable, Codable {
    var id = UUID().uuidString.lowercased()
    var minutesId: String?
    var subject: String
    var text: String
    var due: Day?
    var done = false
    var conflictOf: String?

    private enum CodingKeys: String, CodingKey {
        case minutesId, subject, text, due, done, conflictOf
    }
}

enum Speaker: String, Codable, CaseIterable {
    case teacher, student

    var label: String { self == .teacher ? "先生" : "生徒" }
    var other: Speaker { self == .teacher ? .student : .teacher }
}

/// 文字起こしの1発言。時刻は録音の先頭からの秒数。
struct Utterance: Codable, Hashable, Identifiable {
    var id = UUID()
    var start: Double
    var end: Double
    var speaker: Speaker = .teacher
    var text: String
    /// 「えー」なども省かずに書いた文。text と同じ時は nil。
    var full: String?
    /// text の中で、聞き取りに自信がない言葉
    var doubts: [String]?
    /// 休み時間の会話など、授業ではない所
    var aside: Bool?
    /// AI や本文で直す前の文。直していなければ nil。
    var original: String?
    /// 別のやり方で聞いた文。同じなら nil。
    var other: String?
    /// 声の主。0 が先生、1 から後が生徒。見分けていなければ nil。
    var voice: Int?
}

struct Transcript: Codable, Equatable {
    var utterances: [Utterance] = []
    /// 録音全体を授業後に処理したもの。false は録音中の途中結果。
    var complete = false
    /// 話題の見出し
    var topics: [Topic]?

    var isEmpty: Bool { utterances.allSatisfy { $0.text.isEmpty } }
    /// 休み時間の会話などを除いた、授業の中の発言
    var spoken: [Utterance] { utterances.filter { $0.aside != true } }
    /// 話す人を「生徒」に切り替えた所がある
    var hasStudent: Bool { utterances.contains { $0.speaker == .student } }
}

/// 録音1回分の情報。id は議事録と共通。
struct Lesson: Codable, Identifiable, Equatable {
    enum Stage: String, Codable {
        /// 録音中、または録音中に終了した
        case recording
        /// 録音が終わり、文字起こし待ち
        case recorded
        /// 文字起こしが終わり、議事録待ち
        case transcribed
        /// 議事録まで完成
        case summarized
    }

    struct SpeakerChange: Codable, Equatable {
        var time: Double
        var speaker: Speaker
    }

    var id = UUID().uuidString.lowercased()
    var date: Day
    var period: Int?
    var subject: String
    var startedAt: Date
    var endedAt: Date?
    var autoStopAt: Date?
    var duration: Double = 0
    var marks: [Mark] = []
    var speakerChanges: [SpeakerChange] = []
    var stage: Stage = .recording
    /// 最後の処理が失敗した理由。成功したら消す。
    var failure: String?
    /// 失敗した後に、次にすること
    var step: NextStep?
    /// 「取り込み」のフォルダから入れた時の、元のファイルの目印
    var source: String?
    /// この授業だけの議事録の長さ。nil なら設定のとおり。
    var length: MinutesLength?

    mutating func fail(_ trouble: Trouble?) {
        failure = trouble?.message
        step = trouble?.step
    }

    func speaker(at time: Double) -> Speaker {
        speakerChanges.last { $0.time <= time }?.speaker ?? .teacher
    }
}

func periodLabel(_ period: Int?) -> String {
    period.map { "\($0)時間目" } ?? "時間外"
}
