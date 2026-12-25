import Foundation

/// 登録した言葉の番号の並びを、頭から順にたどる木。言葉の途中にいる時は、その続きに当たる番号に加点する。
/// 点の付け方は NeMo の phrase boosting と同じ。Haas-ASR（Third Intelligence、Apache License 2.0）の BoostingTree を短く書き直したもの。
public final class HaasWordTree: @unchecked Sendable {
    public static let root = 0

    private struct Node {
        var depth: Int
        var isEnd = false
        var children: [Int: Int] = [:]
        /// ここまでの並びが合わなくなった時に、続きとして読み直せる場所
        var fallback = HaasWordTree.root
    }

    private var nodes = [Node(depth: 0)]
    private let strength: Float
    private let vocabulary: Int
    private let lock = NSLock()
    private var made: [Int: HaasBuffer] = [:]

    init(_ sequences: [[Int]], strength: Float, vocabulary: Int) {
        self.strength = strength
        self.vocabulary = vocabulary
        for tokens in sequences {
            var node = Self.root
            for token in tokens {
                if let child = nodes[node].children[token] {
                    node = child
                } else {
                    nodes.append(Node(depth: nodes[node].depth + 1))
                    nodes[node].children[token] = nodes.count - 1
                    node = nodes.count - 1
                }
            }
            if node != Self.root { nodes[node].isEnd = true }
        }
        // 浅い所から順に、読み直せる場所を決める
        var queue = Array(nodes[Self.root].children.values), index = 0
        while index < queue.count {
            let node = queue[index]
            index += 1
            for (token, child) in nodes[node].children {
                nodes[child].fallback = next(nodes[node].fallback, token)
                queue.append(child)
            }
        }
    }

    /// position の後に token が来た時の場所
    public func next(_ position: Int, _ token: Int) -> Int {
        var node = position
        while true {
            if let child = nodes[node].children[token] { return child }
            guard node != Self.root else { return Self.root }
            node = nodes[node].fallback
        }
    }

    /// position にいる時の、番号ごとの加点。言葉の途中でやめる番号からは、それまでの加点を取り消す。
    public func bonus(_ position: Int) -> HaasBuffer {
        lock.lock()
        defer { lock.unlock() }
        if let bonus = made[position] { return bonus }
        var steps: [(node: Int, taken: Float)] = [], node = position, taken: Float = 0
        while node != Self.root {
            steps.append((node, taken))
            let fallback = nodes[node].fallback
            if !nodes[node].isEnd { taken += Self.total(nodes[fallback].depth) - Self.total(nodes[node].depth) }
            node = fallback
        }
        steps.append((Self.root, taken))
        let bonus = HaasBuffer(vocabulary)
        bonus.pointer.update(repeating: taken * strength, count: vocabulary)
        for (node, taken) in steps.reversed() {
            for (token, child) in nodes[node].children { bonus.pointer[token] = (taken + Self.score(nodes[child].depth)) * strength }
        }
        made[position] = bonus
        return bonus
    }

    /// depth 番目の番号の点。言葉の後ろへ進むほど大きい。
    private static func score(_ depth: Int) -> Float { depth == 1 ? 1 : 0.5 + log(Float(depth)) }

    /// depth 番目までの点の合計
    private static func total(_ depth: Int) -> Float { depth == 0 ? 0 : (1...depth).reduce(0) { $0 + score($1) } }
}
