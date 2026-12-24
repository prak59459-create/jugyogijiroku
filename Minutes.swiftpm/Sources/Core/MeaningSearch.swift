import Accelerate
import Foundation

/// 意味の近さで探す。文を、長さを 1 にそろえた数の列（ベクトル）にして、向きの近さを比べる。
enum MeaningSearch {
    /// 1 つの議事録の行と、その数の列。1 年分でも場所を取らないように、1 つの数を 1 バイトで持つ。
    struct Page: Codable, Equatable, Sendable {
        /// 作った時の本文
        var body: String
        var lines: [String]
        /// 行の順に並べた数の列
        private var values = Data()
        /// values の 1 が表す大きさ
        private var step: Float = 1

        /// - Parameter vectors: 行ごとの数の列。列の長さは、みな同じ。
        init(body: String, lines: [String], vectors: [[Float]]) {
            self.body = body
            self.lines = lines
            let all = vectors.flatMap(MeaningSearch.unit)
            let peak: Float = all.isEmpty ? 0 : vDSP.maximumMagnitude(all)
            guard peak > 0 else { return }
            step = peak / 127
            let bytes = vDSP.floatingPointToInteger(vDSP.divide(all, step), integerType: Int8.self, rounding: .towardNearestInteger)
            values = bytes.withUnsafeBytes { Data($0) }
        }

        /// それぞれの行と query の、向きの近さ。query は、長さを 1 にそろえておく。
        func scores(_ query: [Float]) -> [Float] {
            guard !lines.isEmpty, values.count == lines.count * query.count else { return [] }
            let all = values.withUnsafeBytes { vDSP.integerToFloatingPoint($0.bindMemory(to: Int8.self), floatingPointType: Float.self) }
            var scores = [Float](repeating: 0, count: lines.count)
            vDSP_mmul(all, 1, query, 1, &scores, 1, vDSP_Length(lines.count), 1, vDSP_Length(query.count))
            return vDSP.multiply(step, scores)
        }
    }

    struct Found: Equatable, Sendable {
        /// 議事録の id
        var id: String
        var line: String
        var score: Float
    }

    /// 長さを 1 にそろえる
    static func unit(_ vector: [Float]) -> [Float] {
        let length: Float = vector.isEmpty ? 0 : vDSP.sumOfSquares(vector).squareRoot()
        return length > 0 ? vDSP.divide(vector, length) : vector
    }

    /// 意味を比べる行。短いものと、自分のメモは使わない。
    static func lines(of minutes: Minutes) -> [String] {
        MinutesText.sections(of: minutes.body).filter { $0.heading != SubjectTemplate.memo }.flatMap(\.lines)
            .map { MinutesText.withoutTimes(NoteLine($0).text).replacing("**", with: "") }.filter { $0.count >= 6 }
    }

    /// 意味の近い行のある議事録を、近い順に count 個。近くないものは出さないように、全部の行の平均よりはっきり高いものだけにする。
    static func best(_ query: [Float], in pages: [String: Page], count: Int = 10) -> [Found] {
        let query = unit(query)
        var all: [Float] = [], tops: [Found] = []
        for (id, page) in pages {
            let scores = page.scores(query)
            guard !scores.isEmpty else { continue }
            let top = vDSP.indexOfMaximum(scores)
            tops.append(Found(id: id, line: page.lines[Int(top.0)], score: top.1))
            all += scores
        }
        guard !all.isEmpty else { return [] }
        let mean: Float = vDSP.mean(all), spread: Float = vDSP.rootMeanSquare(vDSP.add(-mean, all))
        let limit = mean + max(spread, 0.01)
        return Array(tops.filter { $0.score > limit }.sorted { ($0.score, $1.id) > ($1.score, $0.id) }.prefix(count))
    }
}
