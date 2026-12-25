import Foundation

/// これまでの文章（頼んだ文章と、書いた文章）から同じ並びを探して、続きのトークンを予想する。
///
/// 議事録には、文字起こしに出てきた言葉や、前と同じ書き方がよく出てくるので、続きが同じになりやすい。
/// 予想は GGUFSpeculativeEvaluator の verify でまとめて確かめるので、外れても、書く文章は変わらない（速さだけが変わる）。
public struct GGUFGuesser {
    /// 同じ並びの見つかり方。これごとに、当たりやすさが違う
    private struct Kind: Hashable {
        /// 一致した長さ
        var length: Int
        /// 見つかった所のうち、続きが同じだった割合（4 分のいくつか）。1 か所だけなら nil
        var share: Int?
    }

    private struct Tally {
        var tries = 0.0
        var hits = 0.0
    }

    /// 比べる長さと、比べる所の数（新しい順）の上限
    private static let longest = 8, places = 300
    /// 9B のモデルが書いた議事録 4 つで数えた、当たった割合（一致した長さごと）。1 か所だけの時と、どこも同じ続きだった時
    private static let once = [0.37, 0.53, 0.65, 0.64, 0.62, 0.62, 0.65, 0.76]
    private static let always = [0.84, 0.79, 0.74, 0.90, 0.90, 0.95, 0.90, 0.90]

    private var tokens: [Int] = []
    /// トークンごとの、次のトークンの位置
    private var following: [Int: [Int]] = [:]
    /// 見つかり方ごとの、これまでに当たった数。上の割合を、このモデルとこの文章に合わせて直していく
    private var tallies: [Kind: Tally] = [:]
    /// 前の予想の、見つかり方
    private var kinds: [Kind] = []

    public init() {}

    public mutating func append(_ token: Int) {
        if let last = tokens.last { following[last, default: []].append(tokens.count) }
        tokens.append(token)
    }

    /// 続きの予想（limit 個まで）。確かめる時間に見合わない所からは、予想しない
    /// - Parameter cost: 一緒に確かめるトークンを 1 つ増やすと延びる時間（1 トークンだけの計算を 1 として）
    public mutating func guess(limit: Int, cost: Double) -> [Int] {
        var context = Array(tokens.suffix(Self.longest)), guesses: [Int] = [], chance = 1.0
        kinds = []
        while guesses.count < limit, let next = next(after: context) {
            // 途中で外れると、そこまでの予想は、次の計算でもう 1 度読むことになる
            let before = Double(guesses.count)
            guard chance * next.chance > cost * (1 + chance * before) / (1 + cost * before) else { break }
            chance *= next.chance
            guesses.append(next.token)
            kinds.append(next.kind)
            context.append(next.token)
        }
        return guesses
    }

    /// 前の予想が、初めから hits 個当たったことを覚える
    public mutating func learn(hits: Int) {
        // 外れた所より後ろの予想は、当たりか外れか分からない
        for (index, kind) in kinds.prefix(hits + 1).enumerated() {
            tallies[kind, default: Tally()].tries += 1
            if index < hits { tallies[kind, default: Tally()].hits += 1 }
        }
        kinds = []
    }

    private func next(after context: [Int]) -> (token: Int, kind: Kind, chance: Double)? {
        guard let last = context.last, let places = following[last]?.suffix(Self.places) else { return nil }
        var found: [(length: Int, token: Int)] = []
        for place in places.reversed() {
            var length = 1
            while length < Self.longest, length < context.count, place > length,
                  tokens[place - 1 - length] == context[context.count - 1 - length] { length += 1 }
            found.append((length, tokens[place]))
        }
        // いちばん長く一致した、いちばん新しい所の続き
        guard let length = found.map(\.length).max(), let token = found.first(where: { $0.length == length })?.token else { return nil }
        let similar = found.filter { $0.length >= min(length, 4) }
        let share = Double(similar.filter { $0.token == token }.count) / Double(similar.count)
        let kind: Kind, usual: Double
        if similar.count == 1 {
            kind = Kind(length: length, share: nil)
            usual = Self.once[length - 1]
        } else if share == 1 {
            kind = Kind(length: length, share: 4)
            usual = Self.always[length - 1]
        } else {
            kind = Kind(length: min(length, 4), share: Int(share * 4))
            usual = share * (length < 3 ? 0.45 : 0.52)
        }
        // 数えた割合は、初めから 10 回分あるものとして混ぜる
        let tally = tallies[kind] ?? Tally()
        return (token, kind, (usual * 10 + tally.hits) / (10 + tally.tries))
    }
}

/// 1 回の計算の時間が、まとめて読むトークンの数でどれだけ延びるか。端末とモデルで違うので、測りながら直す
public struct GGUFPassCost {
    /// トークンを 1 つ増やすと延びる時間（1 トークンだけの計算を 1 として）。1 トークンだけの計算をまだ測っていなければ nil
    public var extra: Double? { single == nil ? nil : ratio }

    private var single: Double?
    private var ratio = 0.3

    public init() {}

    public mutating func add(tokens: Int, seconds: Double) {
        guard tokens > 1 else {
            single = single.map { $0 + (seconds - $0) * 0.1 } ?? seconds
            return
        }
        guard let single, single > 0 else { return }
        ratio += (min(max((seconds / single - 1) / Double(tokens - 1), 0), 1) - ratio) * 0.1
    }
}
