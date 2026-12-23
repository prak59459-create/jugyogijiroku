import Foundation
import Testing
@testable import MinutesCore

/// まとめて計算する部品（iPad と Mac では Accelerate）が、1 つずつの計算と同じになるか確かめる。
/// 短い長さ、飛び飛びの並び、入力と同じ場所への書き込みは、CPU の種類によって別の作りになっている。
@Suite struct MathTests {
    typealias In = UnsafePointer<Float>
    typealias Out = UnsafeMutablePointer<Float>

    private static let counts = [1, 2, 3, 4, 5, 7, 8, 15, 16, 17, 32, 33, 64, 100]

    /// 決まった乱数
    private func numbers(_ count: Int, seed: UInt64) -> [Float] {
        var random = MiniRandom(seed: seed)
        return (0..<count).map { _ in Float(random.nextNormal()) }
    }

    private func difference(_ a: [Float], _ b: [Float]) -> Float {
        a.count == b.count ? zip(a, b).map { abs($0 - $1) }.max() ?? 0 : .infinity
    }

    /// 結果を別の場所に書く時と、a と同じ場所に書く時の両方を比べる
    private func compare(_ name: String, tolerance: Float = 1e-5, _ expected: (Float, Float) -> Float, _ work: (In, In, Out, Int) -> Void) {
        for count in MathTests.counts {
            let a = numbers(count, seed: 1), b = numbers(count, seed: 2).map { abs($0) + 0.5 }
            let right = zip(a, b).map { expected($0, $1) }
            var apart = [Float](repeating: 0, count: count), same = a
            work(a, b, &apart, count)
            same.withUnsafeMutableBufferPointer { work(In($0.baseAddress!), b, $0.baseAddress!, count) }
            #expect(difference(apart, right) < tolerance, "\(name) \(count) 個")
            #expect(difference(same, right) < tolerance, "\(name) \(count) 個、同じ場所")
        }
    }

    @Test func computesElementByElement() {
        compare("add", { $0 + $1 }) { MiniVector.add($0, $1, $2, $3) }
        compare("multiply", { $0 * $1 }) { MiniVector.multiply($0, $1, $2, $3) }
        compare("divide", { $0 / $1 }) { MiniVector.divide($0, $1, $2, $3) }
        compare("multiplyAdd", { $0 * $1 + $1 }) { MiniVector.multiplyAdd($0, $1, $1, $2, $3) }
        compare("scale", { a, _ in a * 0.3 }) { a, _, out, n in MiniVector.scale(a, 0.3, out, n) }
        compare("scaleAdd", { $0 * 0.3 + $1 }) { MiniVector.scaleAdd($0, 0.3, $1, $2, $3) }
        compare("scaleShift", { a, _ in a * 0.3 + 0.7 }) { a, _, out, n in MiniVector.scaleShift(a, 0.3, 0.7, out, n) }
        compare("shift", { a, _ in a + 0.7 }) { a, _, out, n in MiniVector.shift(a, 0.7, out, n) }
        compare("exp", tolerance: 1e-4, { a, _ in Foundation.exp(a) }) { a, _, out, n in MiniVector.exp(a, out, n) }
        compare("tanh", { a, _ in Foundation.tanh(a) }) { a, _, out, n in MiniVector.tanh(a, out, n) }
        compare("sqrt", { a, _ in abs(a).squareRoot() }) { a, _, out, n in
            MiniVector.multiply(a, a, out, n)
            MiniVector.sqrt(out, out, n)
            MiniVector.sqrt(out, out, n)
        }
    }

    /// 飛び飛びの a を掛けながら、同じ場所に足していく
    @Test(arguments: [1, 2, 3, 7]) func addsProductsWithStride(stride: Int) {
        for count in MathTests.counts {
            let a = numbers(count * stride, seed: 3), b = numbers(count, seed: 4), start = numbers(count, seed: 5)
            var out = start
            out.withUnsafeMutableBufferPointer { MiniVector.multiplyAdd(a, stride: stride, b, into: $0.baseAddress!, count: count) }
            let right = (0..<count).map { start[$0] + a[$0 * stride] * b[$0] }
            #expect(difference(out, right) < 1e-5, "\(count) 個、\(stride) つおき")
        }
    }

    @Test func sumsUp() {
        for count in MathTests.counts {
            let a = numbers(count, seed: 6), b = numbers(count, seed: 7)
            #expect(abs(MiniVector.sum(a, count) - a.reduce(0, +)) < 1e-4, "\(count) 個")
            #expect(MiniVector.maximum(a, count) == a.max(), "\(count) 個")
            #expect(abs(MiniMath.dot(a, b, count: count) - zip(a, b).reduce(0) { $0 + $1.0 * $1.1 }) < 1e-4, "\(count) 個")
            #expect(abs(MiniMath.sumOfSquares(a, count: count) - a.reduce(0) { $0 + $1 * $1 }) < 1e-4, "\(count) 個")
        }
    }

    @Test(arguments: [false, true], [false, true]) func multipliesMatrices(transA: Bool, transB: Bool) {
        for (m, n, k) in [(1, 1, 8), (1, 8, 1), (1, 40, 8), (1, 8, 40), (5, 7, 3), (6, 1, 9), (3, 4, 1), (17, 33, 16), (64, 5, 32)] {
            for gap in [0, 3] {
                let lda = (transA ? m : k) + gap, ldb = (transB ? k : n) + gap, ldc = n + gap
                let a = numbers((transA ? k : m) * lda, seed: 8), b = numbers((transB ? n : k) * ldb, seed: 9), start = numbers(m * ldc, seed: 10)
                for (alpha, beta) in [(Float(1), Float(0)), (0.5, 1)] {
                    var c = start, right = start
                    MiniMath.gemm(transA: transA, transB: transB, m: m, n: n, k: k, alpha: alpha, a: a, lda: lda, b: b, ldb: ldb, beta: beta, c: &c, ldc: ldc)
                    MiniMath.naiveGemm(
                        transA: transA, transB: transB, m: m, n: n, k: k, alpha: alpha, a: a, lda: lda, b: b, ldb: ldb, beta: beta, c: &right, ldc: ldc)
                    #expect(difference(c, right) < 1e-4, "\(m)×\(n)×\(k)、すき間 \(gap)、\(alpha)・\(beta)")
                }
            }
        }
    }

    @Test(arguments: [false, true]) func rotatesPairs(split: Bool) {
        for pairs in [2, 4, 8, 16, 32] {
            let angles = numbers(pairs, seed: 11), start = numbers(pairs * 2, seed: 12)
            var cosines = [Float](repeating: 0, count: pairs), sines = cosines, x = start, scratch = start
            GGUFKernels.cosSin(angles, count: pairs, cos: &cosines, sin: &sines)
            GGUFKernels.rotate(&x, pairs: pairs, split: split, cos: cosines, sin: sines, scratch: &scratch)
            var right = start
            for index in 0..<pairs {
                let first = split ? index : index * 2, other = split ? index + pairs : index * 2 + 1
                let c = Foundation.cos(angles[index]), s = Foundation.sin(angles[index])
                right[first] = start[first] * c - start[other] * s
                right[other] = start[first] * s + start[other] * c
            }
            #expect(difference(x, right) < 1e-5, "\(pairs) 組")
        }
    }

    @Test func normalizesAndActivates() {
        for count in MathTests.counts {
            let start = numbers(count, seed: 13), weight = numbers(count, seed: 14)
            var x = start, scratch = start
            x.withUnsafeMutableBufferPointer {
                GGUFKernels.rmsNorm(In($0.baseAddress!), weight: weight, rows: 1, columns: count, epsilon: 1e-5, into: $0.baseAddress!)
            }
            let size = (start.reduce(0) { $0 + $1 * $1 } / Float(count) + 1e-5).squareRoot()
            #expect(difference(x, zip(start, weight).map { $0 / size * $1 }) < 1e-4, "rmsNorm \(count) 個")

            x = start
            GGUFKernels.activate(.silu, &x, count: count, scratch: &scratch)
            #expect(difference(x, start.map { $0 / (1 + Foundation.exp(-$0)) }) < 1e-4, "silu \(count) 個")

            x = start
            GGUFKernels.softmax(&x, count: count)
            let total = start.reduce(0) { $0 + Foundation.exp($1) }
            #expect(difference(x, start.map { Foundation.exp($0) / total }) < 1e-5, "softmax \(count) 個")
        }
    }

    @Test func convertsBytes() {
        for count in MathTests.counts {
            let bytes = (0..<count).map { Int8(truncatingIfNeeded: $0 * 37 - 90) }, row = numbers(count, seed: 15)
            var floats = [Float](repeating: 0, count: count), rounded = [Int8](repeating: 0, count: count), scratch = floats
            GGUFKernels.int8ToFloat(bytes, &floats, count: count)
            #expect(floats == bytes.map { Float($0) }, "\(count) 個")
            let scale = GGUFKernels.quantizeRow(row, count: count, into: &rounded, scratch: &scratch)
            #expect(difference(rounded.map { Float($0) * scale }, row) <= scale * 1.001, "\(count) 個")
        }
    }
}
