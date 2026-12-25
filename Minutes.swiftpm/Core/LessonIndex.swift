import Foundation

/// 授業ごとに調べたことを覚えておき、変わった議事録だけ調べ直す
struct Remembered<Value> {
    private var known: [String: (minutes: Minutes, value: Value)] = [:]
    private let find: (Minutes) -> Value

    init(_ find: @escaping (Minutes) -> Value) { self.find = find }

    subscript(_ id: String) -> Value? { known[id]?.value }

    /// 変わった議事録を調べる。途中でやめた時は false。
    mutating func update(_ all: [Minutes]) -> Bool {
        for item in all where known[item.id]?.minutes != item {
            guard !Task.isCancelled else { return false }
            known[item.id] = (minutes: item, value: find(item))
        }
        return true
    }
}

/// 全部の授業から集めることを、裏で調べる。授業が何百もたまっても待たせないように、授業ごとの結果を覚えておく。
/// 途中でやめた時は、空を返す。
public actor LessonIndex {
    public init() {}

    private var knownTerms = Remembered<Set<String>>(RelatedLessons.terms(of:))
    private var knownExams = Remembered<[ExamDates.Exam]>(ExamDates.written(in:))
    private var knownCards = Remembered<[Card]>(CardMaker.cards(from:))

    /// 関係のある授業
    public func related(to minutes: Minutes, in all: [Minutes]) -> [RelatedLessons.Related] {
        guard knownTerms.update(all + [minutes]) else { return [] }
        return RelatedLessons.related(to: minutes, in: all) { knownTerms[$0.id] ?? [] }
    }

    /// 議事録に書かれた、テストの日。過ぎたものも入る。
    public func exams(in all: [Minutes]) -> [ExamDates.Exam] {
        guard knownExams.update(all) else { return [] }
        return all.flatMap { knownExams[$0.id] ?? [] }
    }

    /// 議事録から作れる、一問一答のカード
    public func cards(in all: [Minutes]) -> [Card] {
        guard knownCards.update(all) else { return [] }
        return all.flatMap { knownCards[$0.id] ?? [] }
    }
}
