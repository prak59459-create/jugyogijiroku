import Foundation
import Testing
@testable import MinutesEngine

private let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures")

/// 使い終わったら消えるファイル
private final class TemporaryFile {
    let url = FileManager.default.temporaryDirectory.appending(path: "guess-\(UUID().uuidString).llw")
    deinit { try? FileManager.default.removeItem(at: url) }
}

private let modelNames = ["tiny-lfm3", "tiny-bonsai", "tiny-bonsai-tied"]

/// 続きを予想して、まとめて確かめる計算
@Suite(.serialized) struct GuessTests {
    /// 前に出てきた並びの続きを予想する。確かめる時間に見合う数だけにする。
    @Test func guessesRepeatedText() {
        var guesser = GGUFGuesser()
        for token in 1...9 { guesser.append(token) }
        var found = guesser.guess(limit: 4, cost: 0.05)
        #expect(found.isEmpty)
        for token in [1, 2, 3] { guesser.append(token) }
        found = guesser.guess(limit: 4, cost: 0.05)
        #expect(found == [4, 5, 6, 7])
        found = guesser.guess(limit: 2, cost: 0.05)
        #expect(found == [4, 5])
        found = guesser.guess(limit: 4, cost: 0.5)
        #expect(found == [4])
        found = guesser.guess(limit: 4, cost: 0.9)
        #expect(found.isEmpty)
        found = guesser.guess(limit: 0, cost: 0)
        #expect(found.isEmpty)
    }

    /// 続きが何通りかある時は、新しい方を選ぶ。どちらも同じくらいあるなら、当たりにくいとみなす。
    @Test func prefersRecentText() {
        var guesser = GGUFGuesser()
        for token in [1, 2, 3, 1, 2, 4, 1, 2] { guesser.append(token) }
        var found = guesser.guess(limit: 1, cost: 0.1)
        #expect(found == [4])
        found = guesser.guess(limit: 1, cost: 0.3)
        #expect(found.isEmpty)
    }

    /// 外れ続けたら予想をやめ、当たり続けたら遠くまで予想する
    @Test func learnsFromResults() {
        var wrong = GGUFGuesser(), right = GGUFGuesser()
        for token in [1, 2, 3, 4, 5, 6, 7, 8, 1, 2, 3] {
            wrong.append(token)
            right.append(token)
        }
        var before = 0, after = 0
        for turn in 0..<30 {
            let guesses = wrong.guess(limit: 4, cost: 0.3)
            if turn == 0 { before = guesses.count }
            after = guesses.count
            wrong.learn(hits: 0)
        }
        #expect(before > 0 && after == 0)
        for turn in 0..<30 {
            let guesses = right.guess(limit: 4, cost: 0.3)
            if turn == 0 { before = guesses.count }
            after = guesses.count
            right.learn(hits: guesses.count)
        }
        #expect(after > before)
    }

    @Test func measuresCost() throws {
        var cost = GGUFPassCost()
        cost.add(tokens: 3, seconds: 2)
        // 1 つだけの計算を測るまでは、比べられない
        #expect(cost.extra == nil)
        cost.add(tokens: 1, seconds: 1)
        let first = try #require(cost.extra)
        for _ in 0..<60 { cost.add(tokens: 3, seconds: 1.2) }
        let last = try #require(cost.extra)
        #expect(first == 0.3 && abs(last - 0.1) < 0.01)
    }

    // MARK: モデルの計算

    private func open(_ name: String) throws -> (GGUFWeightStore, TemporaryFile?) {
        let source = fixtures.appending(path: name + ".gguf")
        guard name == "tiny-lfm3" else { return (try GGUFWeightStore(url: source), nil) }
        let file = TemporaryFile()
        try GGUFConverter.convert(gguf: source, to: file.url, compact: false)
        return (try GGUFWeightStore(url: file.url), file)
    }

    /// まだ読んでいない 1 つと予想をまとめて読み、当たった所まで巻き戻す。それを繰り返しても、1 つずつ読んだ時と同じ点数になる。
    private func check(_ model: any GGUFSpeculativeEvaluator, against plain: any GGUFEvaluator, tolerance: Float) throws {
        let vocabulary = model.config.vocabSize
        let tokens = (0..<80).map { ($0 * $0 * 5 + $0 * 37 + 3) % vocabulary }
        let expected = try tokens.map { try plain.evaluate([$0]) }
        func compare(_ logits: [Float], at place: Int, _ note: String) {
            let difference = logits.count == vocabulary ? zip(logits, expected[place]).map { abs($0 - $1) }.max() ?? .infinity : .infinity
            #expect(difference < tolerance, "\(note)・位置 \(place): ずれ \(difference)")
        }

        var place = 10
        _ = try model.evaluate(Array(tokens[..<place]))
        /// 予想の数と、そのうち初めから当たっている数。外れた後は、当たった所までを、次の計算でもう 1 度読む。
        let steps: [(count: Int, hits: Int)] = [
            (3, 3), (4, 1), (7, 0), (1, 1), (2, 1), (5, 2), (3, 0), (2, 2), (6, 5), (0, 0), (1, 0), (4, 3),
        ]
        for step in steps {
            let guesses = (0..<step.count).map { index -> Int in
                let right = tokens[place + 1 + index]
                return index < step.hits ? right : (right + 1) % vocabulary
            }
            try model.verify([tokens[place]] + guesses)
            for index in 0...step.hits { compare(model.verifiedLogits(index), at: place + index, "予想 \(step)") }
            model.accept(step.hits)
            place += step.hits + 1
            #expect(model.length == place)
            if model.config.hasRecurrentState { #expect(model.replayCount == (step.hits < step.count ? step.hits : 0)) }
            guard step.count == 5 else { continue }
            // 間に、予想しない計算がはさまっても同じ
            compare(try model.evaluate([tokens[place]]), at: place, "予想なし")
            place += 1
        }
        compare(try model.evaluate([tokens[place]]), at: place, "予想なし")
        compare(try model.evaluate(Array(tokens[(place + 1)...])), at: tokens.count - 1, "まとめて")
        // 写してある所より前へも戻れる
        model.truncate(to: 5)
        compare(try model.evaluate([tokens[5]]), at: 5, "戻って")
    }

    @Test(arguments: modelNames) func matchesOneByOne(name: String) throws {
        let (store, file) = try open(name)
        defer { withExtendedLifetime(file) {} }
        // まとめて計算すると足す順番が変わるので、少しだけずれる
        try check(try GGUFModel(store: store, maxContext: 256), against: try GGUFModel(store: store, maxContext: 256), tolerance: 0.003)
    }

    #if canImport(Metal)
    @Test(.enabled(if: hasAppleGPU, "Apple シリコンの GPU が要る"), arguments: modelNames) func matchesOneByOneOnGPU(name: String) throws {
        let (store, file) = try open(name)
        defer { withExtendedLifetime(file) {} }
        func model() throws -> GGUFMetalModel { try GGUFMetalModel(store: store, maxContext: 256, cacheInHalf: false) }
        // 8 つ以上は、行列の掛け算（入力が半精度）になるので、ずれが少し大きい
        try check(try model(), against: try model(), tolerance: 0.05)
    }
    #endif
}
