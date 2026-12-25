import Foundation
import MinutesEngine

extension Data {
    /// Float を並べたもの
    init(floats: [Float]) { self = floats.withUnsafeBufferPointer { Data(buffer: $0) } }

    var floats: [Float] {
        var values = [Float](repeating: 0, count: count / MemoryLayout<Float>.stride)
        _ = values.withUnsafeMutableBytes { copyBytes(to: $0) }
        return values
    }
}

/// 1 つの授業で見分けた、人ごとの声。0 が先生、n が生徒 n。
public struct LessonVoices: Codable, Equatable, Sendable {
    public struct Person: Codable, Equatable, Sendable {
        /// 長さが 1 の声紋（Float を並べたもの）
        public var print: Data
        public var seconds: Double

        init(_ voice: VoiceGroups.Voice) {
            print = Data(floats: voice.print)
            seconds = voice.seconds
        }

        public var voice: VoiceGroups.Voice { VoiceGroups.Voice(print: print.floats, seconds: seconds) }
    }

    public var people: [Int: Person] = [:]

    public init(_ voices: [VoiceGroups.Voice] = []) {
        for (number, voice) in voices.enumerated() where !voice.print.isEmpty { people[number] = Person(voice) }
    }

    /// 2 人の番号を入れ替える
    public mutating func swap(_ a: Int, _ b: Int) { (people[a], people[b]) = (people[b], people[a]) }

    /// number の声を、target の声にする。target がもうあれば、合わせて 1 人にする。
    public mutating func give(_ number: Int, to target: Int) {
        guard number != target, let moved = people.removeValue(forKey: number) else { return }
        guard let old = people[target] else { return people[target] = moved }
        let sum = VoiceGroups.join(VoiceGroups.join(nil, old.voice), moved.voice)
        people[target] = Person(VoiceGroups.Voice(print: VoiceGroups.unit(sum.print), seconds: sum.seconds))
    }
}

extension Transcript {
    /// 声が number の発言を、全部 target の人のものにする。0 が先生。
    public mutating func give(_ number: Int, to target: Int) {
        for index in utterances.indices where utterances[index].voice == number { utterances[index].give(to: target) }
    }

    /// 声が a の発言と b の発言を入れ替える
    public mutating func swap(_ a: Int, _ b: Int) {
        for index in utterances.indices {
            switch utterances[index].voice {
            case a?: utterances[index].give(to: b)
            case b?: utterances[index].give(to: a)
            default: break
            }
        }
    }

    /// 声で見分けた結果を付ける。録音中に自分で切り替えた授業では、話した人はそのままにして、どの生徒かだけを付ける。
    public mutating func mark(_ speakers: [VoiceGroups.Speaker?], keepsSpeakers: Bool) {
        for (index, speaker) in zip(utterances.indices, speakers) {
            utterances[index].voice = nil
            switch speaker {
            case nil: break
            case .teacher?:
                if !keepsSpeakers || utterances[index].speaker == .teacher { utterances[index].give(to: 0) }
            case .student(let number)?:
                if keepsSpeakers, utterances[index].speaker == .teacher { break }
                utterances[index].give(to: number)
            }
        }
    }
}

extension Utterance {
    /// voice が 0 なら先生、nil なら、どの生徒か分からない生徒の発言にする
    public mutating func give(to voice: Int?) {
        speaker = voice == 0 ? .teacher : .student
        self.voice = voice
    }
}

/// 先生ごとに覚えた、声と、よく使う言葉。授業を重ねるほど、先生の声を見分けやすく、まわりの話し声から聞き分けやすくなる。
public struct TeacherBook: Codable, Equatable, Sendable {
    /// 1 つの授業から覚えたこと
    public struct Part: Codable, Equatable, Sendable {
        public var lesson: String
        public var date: Day
        /// 先生の声。短すぎた時は nil。
        public var voice: LessonVoices.Person?
        /// 先生の声だけを追って聞き直すための声紋（FocusPrinter が作る、Float を並べたもの）。聞き直していなければ nil。
        public var focus: Data?
        /// 何度も言った言葉
        public var words: [String]
    }

    /// 先生 1 人から覚えておく授業の数。声は少しずつ変わるので、新しいものだけを使う。
    public static let kept = 12
    /// 聞き取りの手がかりにする言葉の数。多すぎると、自分で登録した言葉が効きにくくなる。
    public static let hints = 40
    /// 声を覚える、いちばん短い長さ（秒）
    static let shortest = 60.0

    /// 先生の名前（時間割に書いていなければ科目）→ 授業
    public private(set) var teachers: [String: [Part]] = [:]

    public init() {}

    public mutating func learn(_ part: Part, of teacher: String) {
        // 科目を直した時に、前の先生のほうに残さない
        forget(lesson: part.lesson)
        guard !teacher.isEmpty, part.voice != nil || !part.words.isEmpty else { return }
        let all = (teachers[teacher] ?? []) + [part]
        teachers[teacher] = Array(all.sorted { ($0.date, $0.lesson) < ($1.date, $1.lesson) }.suffix(TeacherBook.kept))
    }

    /// 1 つの授業から、先生の声と言葉を覚える。先生があまり話していない授業では、声は覚えない。
    public mutating func learn(_ lesson: Lesson, _ transcript: Transcript, _ voices: LessonVoices, focus: [Float]? = nil, timetable: Timetable) {
        let all = voices.people.values.reduce(0) { $0 + $1.seconds }
        let teacher = voices.people[0].flatMap { $0.seconds >= TeacherBook.shortest && $0.seconds * 2 >= all ? $0 : nil }
        var part = Part(lesson: lesson.id, date: lesson.date, voice: teacher, words: TeacherBook.words(in: transcript.utterances))
        if let teacher {
            // 声を見分け直しただけなら、前に作った声紋を残す
            let old = teachers.values.joined().first { $0.lesson == lesson.id && TeacherBook.isSame($0.voice, teacher) }
            part.focus = focus.map { Data(floats: $0) } ?? old?.focus
        }
        learn(part, of: TeacherBook.names(for: lesson, in: timetable)[0])
    }

    private static func isSame(_ a: LessonVoices.Person?, _ b: LessonVoices.Person?) -> Bool {
        guard let a, let b else { return false }
        return VoiceGroups.similarity(a.voice.print, b.voice.print) >= VoiceGroups.same
    }

    public mutating func forget(lesson: String) {
        for (teacher, parts) in teachers {
            let rest = parts.filter { $0.lesson != lesson }
            if rest.count < parts.count { teachers[teacher] = rest.isEmpty ? nil : rest }
        }
    }

    public mutating func forget(teacher: String) { teachers[teacher] = nil }

    /// この授業の先生を探す時の名前。時間割に書いた先生の名前、科目の順。
    public static func names(for lesson: Lesson, in timetable: Timetable) -> [String] {
        [timetable.teacher(of: lesson.subject, on: lesson.date, period: lesson.period), lesson.subject].compactMap { $0 }
    }

    /// この授業の先生の声。まだ覚えていなければ nil。
    public func voice(for lesson: Lesson, in timetable: Timetable) -> [Float]? {
        TeacherBook.names(for: lesson, in: timetable).lazy.compactMap { voice(of: $0) }.first
    }

    /// 聞き直す時に、この授業の先生の声だけを追うための声紋。まだ覚えていなければ nil。
    public func focus(for lesson: Lesson, in timetable: Timetable) -> [Float]? {
        TeacherBook.names(for: lesson, in: timetable).lazy.compactMap { name in
            TeacherBook.average(sameVoice(of: name).compactMap { part in part.focus.map { VoiceGroups.Voice(print: $0.floats, seconds: 1) } })
        }.first
    }

    /// この授業の先生がよく使う言葉
    public func words(for lesson: Lesson, in timetable: Timetable) -> [String] {
        TeacherBook.names(for: lesson, in: timetable).lazy.map { words(of: $0) }.first { !$0.isEmpty } ?? []
    }

    /// 覚えた声を合わせた声紋
    public func voice(of teacher: String) -> [Float]? { TeacherBook.average(sameVoice(of: teacher).compactMap { $0.voice?.voice }) }

    /// 同じ人の声だった授業。代わりの先生の授業が混じっていても、いちばん多い人のものだけにする。
    private func sameVoice(of teacher: String) -> [Part] {
        let parts = (teachers[teacher] ?? []).filter { $0.voice != nil }
        let groups = parts.map { part in parts.filter { TeacherBook.isSame($0.voice, part.voice) } }
        // 同じ数なら、新しい方
        return groups.indices.max(by: { (groups[$0].count, $0) < (groups[$1].count, $1) }).map { groups[$0] } ?? []
    }

    /// 長さが 1 の声紋にする。1 つもなければ nil。
    private static func average(_ voices: [VoiceGroups.Voice]) -> [Float]? {
        voices.reduce(Optional<VoiceGroups.Voice>.none) { VoiceGroups.join($0, $1) }.map { VoiceGroups.unit($0.print) }
    }

    /// 2 つ以上の授業に出てきた言葉を、その先生だけが使うもの、多いもの、長いものの順に。
    /// 何人もの先生が使う言葉は、手がかりにならないので除く。
    public func words(of teacher: String) -> [String] {
        var counts: [String: Int] = [:]
        for part in teachers[teacher] ?? [] { for word in part.words { counts[word, default: 0] += 1 } }
        let others = teachers.filter { $0.key != teacher }.map { Set($0.value.flatMap(\.words)) }
        var found: [(word: String, count: Int, others: Int)] = []
        for (word, count) in counts where count >= 2 {
            let users = others.filter { $0.contains(word) }.count
            if users < 2 { found.append((word: word, count: count, others: users)) }
        }
        found.sort { ($0.others, -$0.count, -$0.word.count, $0.word) < ($1.others, -$1.count, -$1.word.count, $1.word) }
        return found.prefix(TeacherBook.hints).map(\.word)
    }

    /// 1 つの授業で、先生が 2 回以上言った言葉。聞き取りに自信がない言葉は覚えない。
    public static func words(in utterances: [Utterance]) -> [String] {
        var counts: [String: Int] = [:]
        for utterance in utterances where utterance.speaker == .teacher && utterance.aside != true {
            for word in Letters.runs(of: utterance.text) where (2...12).contains(word.count) && !TermExtractor.common.contains(word) {
                // 数だけのものは、言葉ではない
                guard !word.allSatisfy({ $0.isNumber || $0.isPunctuation }) else { continue }
                if let doubts = utterance.doubts, doubts.contains(where: { $0.contains(word) || word.contains($0) }) { continue }
                counts[word, default: 0] += 1
            }
        }
        let often = counts.filter { $0.value >= 2 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        return often.prefix(200).map(\.key)
    }
}

extension Timetable {
    /// その授業の先生の名前。時間割に書いていなければ nil。
    public func teacher(of subject: String, on day: Day, period: Int?) -> String? {
        func name(_ weekday: Int, _ period: Int) -> String? {
            guard let name = details?[Timetable.key(weekday, period)]?.teacher, !name.isEmpty else { return nil }
            return name
        }
        if let period, self.subject(weekday: day.weekday, period: period, isWeekB: isWeekB(day)) == subject, let found = name(day.weekday, period) {
            return found
        }
        // 時間割と違う時限の授業でも、その科目の先生が 1 人だけなら、その人
        var names: Set<String> = []
        for table in [subjects, alternate ?? [:]] {
            for (weekday, periods) in table {
                for (period, other) in periods where other == subject {
                    if let found = name(weekday, period) { names.insert(found) }
                }
            }
        }
        return names.count == 1 ? names.first : nil
    }
}
