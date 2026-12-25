import Foundation

/// 議事録1件。id 以外はサーバーの Minutes と同じ形。
public struct Minutes: Identifiable, Hashable, Codable, Sendable {
    public var id = UUID().uuidString.lowercased()
    public var date: Day
    public var period: Int?
    public var subject: String
    public var title: String
    public var body: String
    public var conflictOf: String?

    public init(
        id: String = UUID().uuidString.lowercased(),
        date: Day,
        period: Int? = nil,
        subject: String,
        title: String,
        body: String,
        conflictOf: String? = nil
    ) {
        self.id = id
        self.date = date
        self.period = period
        self.subject = subject
        self.title = title
        self.body = body
        self.conflictOf = conflictOf
    }

    // id はファイル名や URL で別に持つ
    private enum CodingKeys: String, CodingKey {
        case date, period, subject, title, body, conflictOf
    }
}

/// 宿題1件。id 以外はサーバーの Homework と同じ形。
public struct Homework: Identifiable, Hashable, Codable, Sendable {
    public var id = UUID().uuidString.lowercased()
    public var minutesId: String?
    public var subject: String
    public var text: String
    public var due: Day?
    public var done = false
    public var conflictOf: String?

    public init(
        id: String = UUID().uuidString.lowercased(),
        minutesId: String? = nil,
        subject: String,
        text: String,
        due: Day? = nil,
        done: Bool = false,
        conflictOf: String? = nil
    ) {
        self.id = id
        self.minutesId = minutesId
        self.subject = subject
        self.text = text
        self.due = due
        self.done = done
        self.conflictOf = conflictOf
    }

    private enum CodingKeys: String, CodingKey {
        case minutesId, subject, text, due, done, conflictOf
    }
}

public enum Speaker: String, Codable, CaseIterable, Sendable {
    case teacher, student

    public var label: String { self == .teacher ? "先生" : "生徒" }
    public var other: Speaker { self == .teacher ? .student : .teacher }
}

/// 文字起こしの1発言。時刻は録音の先頭からの秒数。
public struct Utterance: Codable, Hashable, Identifiable {
    public var id = UUID()
    public var start: Double
    public var end: Double
    public var speaker: Speaker = .teacher
    public var text: String
    /// 「えー」なども省かずに書いた文。text と同じ時は nil。
    public var full: String?
    /// text の中で、聞き取りに自信がない言葉
    public var doubts: [String]?
    /// 休み時間の会話など、授業ではない所
    public var aside: Bool?
    /// AI や本文で直す前の文。直していなければ nil。
    public var original: String?
    /// 別のやり方で聞いた文。同じなら nil。
    public var other: String?
    /// 声の主。0 が先生、1 から後が生徒。見分けていなければ nil。
    public var voice: Int?

    public init(
        id: UUID = UUID(),
        start: Double,
        end: Double,
        speaker: Speaker = .teacher,
        text: String,
        full: String? = nil,
        doubts: [String]? = nil,
        aside: Bool? = nil,
        original: String? = nil,
        other: String? = nil,
        voice: Int? = nil
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.speaker = speaker
        self.text = text
        self.full = full
        self.doubts = doubts
        self.aside = aside
        self.original = original
        self.other = other
        self.voice = voice
    }
}

public struct Transcript: Codable, Equatable {
    public var utterances: [Utterance] = []
    /// 録音全体を授業後に処理したもの。false は録音中の途中結果。
    public var complete = false
    /// 話題の見出し
    public var topics: [Topic]?

    public init(utterances: [Utterance] = [], complete: Bool = false, topics: [Topic]? = nil) {
        self.utterances = utterances
        self.complete = complete
        self.topics = topics
    }

    public var isEmpty: Bool { utterances.allSatisfy { $0.text.isEmpty } }
    /// 休み時間の会話などを除いた、授業の中の発言
    public var spoken: [Utterance] { utterances.filter { $0.aside != true } }
    /// 話す人を「生徒」に切り替えた所がある
    var hasStudent: Bool { utterances.contains { $0.speaker == .student } }
}

/// 録音1回分の情報。id は議事録と共通。
public struct Lesson: Codable, Identifiable, Equatable, Sendable {
    public enum Stage: String, Codable, Sendable {
        /// 録音中、または録音中に終了した
        case recording
        /// 録音が終わり、文字起こし待ち
        case recorded
        /// 文字起こしが終わり、議事録待ち
        case transcribed
        /// 議事録まで完成
        case summarized
    }

    public struct SpeakerChange: Codable, Equatable, Sendable {
        public var time: Double
        public var speaker: Speaker

        public init(time: Double, speaker: Speaker) {
            self.time = time
            self.speaker = speaker
        }
    }

    public var id = UUID().uuidString.lowercased()
    public var date: Day
    public var period: Int?
    public var subject: String
    public var startedAt: Date
    public var endedAt: Date?
    public var autoStopAt: Date?
    public var duration: Double = 0
    public var marks: [Mark] = []
    public var speakerChanges: [SpeakerChange] = []
    public var stage: Stage = .recording
    /// 最後の処理が失敗した理由。成功したら消す。
    public var failure: String?
    /// 失敗した後に、次にすること
    public var step: NextStep?
    /// 「取り込み」のフォルダから入れた時の、元のファイルの目印
    public var source: String?
    /// この授業だけの議事録の長さ。nil なら設定のとおり。
    public var length: MinutesLength?

    public init(
        id: String = UUID().uuidString.lowercased(),
        date: Day,
        period: Int? = nil,
        subject: String,
        startedAt: Date,
        endedAt: Date? = nil,
        autoStopAt: Date? = nil,
        duration: Double = 0,
        marks: [Mark] = [],
        speakerChanges: [SpeakerChange] = [],
        stage: Stage = .recording,
        failure: String? = nil,
        step: NextStep? = nil,
        source: String? = nil,
        length: MinutesLength? = nil
    ) {
        self.id = id
        self.date = date
        self.period = period
        self.subject = subject
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.autoStopAt = autoStopAt
        self.duration = duration
        self.marks = marks
        self.speakerChanges = speakerChanges
        self.stage = stage
        self.failure = failure
        self.step = step
        self.source = source
        self.length = length
    }

    public mutating func fail(_ trouble: Trouble?) {
        failure = trouble?.message
        step = trouble?.step
    }

    public func speaker(at time: Double) -> Speaker {
        speakerChanges.last { $0.time <= time }?.speaker ?? .teacher
    }
}

public func periodLabel(_ period: Int?) -> String {
    period.map { "\($0)時間目" } ?? "時間外"
}
