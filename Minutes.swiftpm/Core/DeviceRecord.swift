import Foundation

/// この iPad で重い処理をした時の記録。かかった時間から残り時間を見積もり、最後まで動かなかった時は、次から軽いやり方に変える。
/// iPad ごとに違うので、アプリの外には写さない。
public struct DeviceRecord: Codable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case hearing, writing

        public var label: String { self == .hearing ? "文字起こし" : "議事録" }
        /// 進む順
        public var stages: [Stage] { self == .hearing ? [.loading, .hearing, .telling, .again] : [.loading, .reading, .thinking, .writing] }
    }

    /// 処理の段階
    public enum Stage: String, Codable, CodingKeyRepresentable, Sendable {
        case loading, hearing, reading, thinking, writing
        /// 話している人を見分ける
        case telling
        /// もう 1 度聞く
        case again
    }

    /// 処理 1 回分
    public struct Run: Codable, Equatable, Identifiable, Sendable {
        public enum End: String, Codable, Sendable {
            case done, stopped, memory, failed, crashed

            public var label: String {
                switch self {
                case .done: "最後まで進んだ"
                case .stopped: "途中で止めた"
                case .memory: "メモリ不足"
                case .failed: "失敗"
                case .crashed: "途中でアプリが終了"
                }
            }
        }

        /// 授業の処理ではなく、利用者が待っている頼みごとか、モデルが動くかの試し
        public static let asked = "asked", trial = "trial"

        public var id = UUID()
        /// 授業の id か、asked か trial
        public var lessonID: String
        public var kind: Kind
        /// 使ったモデルか仕組みの名前
        public var engine: String
        public var date = Date()
        /// 録音の長さ（秒）か、読ませた文章の長さ（字）
        public var length: Double
        /// 前に止まった所の続きから始めた
        public var isContinued = false
        /// 1 度しか聞かない設定で文字にした。前の版の記録と、もう 1 度聞く時は nil。
        public var isOnce: Bool?
        /// 段階ごとにかかった秒数
        public var stages: [Stage: Double] = [:]
        /// 書いた文章の長さ（字）
        public var written = 0
        /// いちばん多く使った時のメモリ（バイト）
        public var peak: Int64 = 0
        /// 使えるメモリが、いちばん少なかった時の残り（バイト）
        public var least: Int64?
        /// iPad が熱くなったか
        public var isHot = false
        /// アプリが裏に回っている。その間に終わらせられるのは、異常ではない。
        public var isAway = false
        /// 終わりまでは、落ちたことにしておく
        public var end = End.crashed

        public init(
            id: UUID = UUID(),
            lessonID: String,
            kind: Kind,
            engine: String,
            date: Date = Date(),
            length: Double,
            isContinued: Bool = false,
            isOnce: Bool? = nil,
            stages: [Stage: Double] = [:],
            written: Int = 0,
            peak: Int64 = 0,
            least: Int64? = nil,
            isHot: Bool = false,
            isAway: Bool = false,
            end: End = End.crashed
        ) {
            self.id = id
            self.lessonID = lessonID
            self.kind = kind
            self.engine = engine
            self.date = date
            self.length = length
            self.isContinued = isContinued
            self.isOnce = isOnce
            self.stages = stages
            self.written = written
            self.peak = peak
            self.least = least
            self.isHot = isHot
            self.isAway = isAway
            self.end = end
        }

        public var seconds: Double { stages.values.reduce(0, +) }
        public var isAsked: Bool { lessonID == Run.asked || lessonID == Run.trial }
    }

    /// 一度に聞く音声の数の、標準の値
    static let mostClips = 16
    private static let kept = 50

    /// 新しい順
    public private(set) var runs: [Run] = []
    /// いましている処理。アプリが途中で終わると、これが残る。
    public var current: Run?
    /// 一度に聞く音声の数
    public private(set) var clips = DeviceRecord.mostClips
    /// この iPad では最後まで動かなかったので、使わないことにしたモデル
    public private(set) var tired: Set<String> = []

    public init() {}

    // MARK: 記録する

    /// いましている処理を終わりにして、記録に加える
    public mutating func finish(_ end: Run.End) {
        guard var run = current else { return }
        current = nil
        run.end = end
        runs = Array(([run] + runs).prefix(DeviceRecord.kept))
    }

    /// 起動した時に、前の処理の途中でアプリが落ちていれば、それを記録に加えて返す
    public mutating func recover() -> Run? {
        guard let run = current else { return nil }
        // 裏にいる間は、iPadOS がいつでも終わらせる
        finish(run.isAway ? .stopped : .crashed)
        return run.isAway ? nil : run
    }

    /// 同じ授業の同じ処理で、続けて落ちた回数
    public func crashes(of run: Run) -> Int {
        runs.filter { $0.lessonID == run.lessonID && $0.kind == run.kind }.prefix { $0.end == .crashed }.count
    }

    // MARK: 軽いやり方に変える

    /// 最後まで動かなかった時に、次からのやり方を軽くする。もう軽くできなければ false。
    public mutating func lighten(_ run: Run, by factor: Int) -> Bool {
        // iPadOS や外の AI には、軽いやり方がない
        guard LocalModel.all.contains(where: { $0.name == run.engine }) else { return false }
        if run.kind == .hearing, clips > 1 {
            clips = max(clips / factor, 1)
            return true
        }
        return tired.insert(run.engine).inserted
    }

    /// 元のやり方で、もう一度試せるようにする
    public mutating func forgive() {
        clips = DeviceRecord.mostClips
        tired = []
    }

    // MARK: 残り時間

    /// 前に最後まで進んだ、同じ処理
    public func last(like run: Run) -> Run? {
        runs.first { $0.kind == run.kind && $0.engine == run.engine && $0.isOnce == run.isOnce && $0.end == .done && !$0.isContinued && !$0.isAsked }
    }

    /// そのモデルが動くかを、最後に試した時の記録
    public func trial(of engine: String) -> Run? { runs.first { $0.lessonID == Run.trial && $0.engine == engine } }

    /// 残りの秒数の見積もり。まだ分からない時は nil。
    /// stage は今の段階で、ratio はその進み具合、spent はその段階にかけた秒数。
    public func left(for run: Run, at stage: Stage, ratio: Double?, spent: Double) -> Double? {
        let last = last(like: run)
        /// 前にかかった秒数。聞く時と読む時は、長さに合わせて変える。
        func past(_ stage: Stage) -> Double? {
            guard let last else { return nil }
            let isByLength = [.hearing, .telling, .again, .reading].contains(stage)
            return (last.stages[stage] ?? 0) * (isByLength && last.length > 0 ? run.length / last.length : 1)
        }
        var total: Double
        // 考える長さは上限しか分からないので、前の時間の方が当たる
        if stage == .thinking, let seconds = past(stage) {
            total = max(seconds - spent, 10)
        } else if let ratio, ratio > 0.03, spent > 5 {
            total = spent * (1 - min(ratio, 1)) / ratio
        } else if let seconds = past(stage) {
            total = max(seconds - spent, 10)
        } else {
            return nil
        }
        for later in run.kind.stages.drop(while: { $0 != stage }).dropFirst() {
            if let seconds = past(later) {
                total += seconds
            } else if later == .again {
                // 初めての時は、1 度目と同じくらいかかるとみなす。iPadOS の文字起こしでは、1 度しか聞かない。
                let isTwice = run.engine == LocalModel.transcriber.name && run.isOnce != true
                total += !isTwice ? 0 : stage == .hearing ? spent + total : run.stages[.hearing] ?? 0
            } else if later != .telling {
                // 見分ける時間は短いので、まだ分からなくても見積もる
                return nil
            }
        }
        return total
    }

    /// 「あと約6分」の形
    public static func label(left seconds: Double) -> String {
        guard seconds >= 60 else { return "あと1分くらい" }
        let minutes = Int((seconds / 60).rounded(.up))
        return minutes < 60 ? "あと約\(minutes)分" : "あと約\(minutes / 60)時間\(minutes % 60)分"
    }
}
