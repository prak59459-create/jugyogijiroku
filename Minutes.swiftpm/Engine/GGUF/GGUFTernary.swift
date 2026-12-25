import Dispatch
import Foundation
#if canImport(Accelerate)
import Accelerate
#endif

/// 3 つの値（−1・0・+1）だけの重み（PTQ1_0）。128 個のブロックが 28 バイトで、値の入った 26 バイトと、倍率（半精度）が並ぶ。
///
/// 値は 3 進数にして、前の 24 バイトに 5 個ずつ、後ろの 2 バイトに 4 個ずつ入れてある。バイト b の n 番目の値は
/// floor(3^(n+1) · b ÷ 256) − 3 · floor(3^n · b ÷ 256) − 1。
/// 要素の順番は、初めの 16 バイトの 0 番目の値（16 個）、1 番目の値（16 個）、… 4 番目の値、次の 8 バイトも同じように、
/// 最後の 2 バイトも同じように、の順。
public enum GGUFTernary {
    public typealias In = UnsafePointer<Float>
    public typealias Out = UnsafeMutablePointer<Float>

    /// ブロックの要素の数・バイトの数・値の入ったバイトの数
    public static let elements = 128, bytes = 28, packed = 26
    /// 1 バイトに入る値の数（後ろの 2 バイトは 1 つ少ない）
    public static let digits = 5

    /// 同じ並び方のバイトの組
    private struct Part {
        /// 初めのバイト・バイトの数・1 バイトの値の数・初めの要素
        var byte: Int, width: Int, digits: Int, element: Int
    }

    private static let parts = [
        Part(byte: 0, width: 16, digits: 5, element: 0),
        Part(byte: 16, width: 8, digits: 5, element: 80),
        Part(byte: 24, width: 2, digits: 4, element: 120),
    ]

    static func rowBytes(columns: Int) -> Int { columns / elements * bytes }

    /// バイトごとの値 [256][digits]
    private static let values: [Float] = (0..<256 * digits).map { index -> Float in
        var byte = index / digits
        // 上の桁を 1 つずつ落とす
        for _ in 0..<index % digits { byte = (byte * 3) & 0xFF }
        return Float((byte * 3) >> 8) - 1
    }

    /// 1 ブロックを Float に戻す
    public static func decode(_ block: UnsafePointer<UInt8>, into out: Out) {
        let scale = GGUFQuant.half(UInt16(block[packed]) | UInt16(block[packed + 1]) << 8)
        values.withUnsafeBufferPointer { table in
            for part in parts {
                for index in 0..<part.width {
                    let first = Int(block[part.byte + index]) * digits
                    for digit in 0..<part.digits {
                        out[part.element + digit * part.width + index] = table[first + digit] * scale
                    }
                }
            }
        }
    }

    /// 1 行を Float に戻す
    static func decodeRow(_ matrix: GGUFMatrix, row: Int, into out: Out) {
        let blocks = matrix.columns / elements
        let source = matrix.data.assumingMemoryBound(to: UInt8.self) + row * blocks * bytes
        for block in 0..<blocks { decode(source + block * bytes, into: out + block * elements) }
    }

    // MARK: - 線形層

    /// output[n, r] = Σ_c input[n, c] · W[r, c]（input は count 行 × columns、stride は output の 1 行の長さ）
    static func linear(_ matrix: GGUFMatrix, input: In, count: Int, output: Out, stride: Int, workers: GGUFWorkers) {
        let work = matrix.rows * matrix.columns
        let chunks = work < 100_000 ? 1 : min(workers.chunkCount, max(1, matrix.rows / 32))
        let perChunk = (matrix.rows + chunks - 1) / chunks
        let factors = Factors(input: input, count: count, columns: matrix.columns)
        DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
            let start = chunk * perChunk
            let end = min(matrix.rows, start + perChunk)
            guard start < end else { return }
            linearRows(matrix, start..<end, factors, output: output, stride: stride, scratch: workers.scratch(chunk),
                       capacity: workers.scratchSize)
        }
    }

    #if canImport(Accelerate)
    /// 値を 1 個ずつ取り出さずに掛けるための、入力の組み替え。
    ///
    /// バイト b の n 番目の値は g(n+1) − 3 · g(n) − 1（g(k) = floor(3^k · b ÷ 256)、g(0) = 0）なので、値と入力 x(n) の積の合計は
    /// Σ_k g(k) · (x(k−1) − 3 · x(k)) − Σ_n x(n)（最後の桁だけ g(k) · x(k−1)）。括弧の中と 2 つ目の合計は行によらない。
    private final class Factors {
        let count: Int, columns: Int
        /// [ブロック][k − 1][バイト][トークン]
        let weights: Out
        /// [ブロック][トークン] 入力の合計
        let sums: Out

        init(input: In, count: Int, columns: Int) {
            self.count = count
            self.columns = columns
            let blocks = columns / elements
            weights = .allocate(capacity: max(1, blocks * digits * packed * count))
            sums = .allocate(capacity: max(1, blocks * count))
            var minusThree: Float = -3
            for block in 0..<blocks {
                for token in 0..<count {
                    let x = input + token * columns + block * elements
                    vDSP_sve(x, 1, sums + block * count + token, vDSP_Length(elements))
                    for part in parts {
                        let width = vDSP_Length(part.width)
                        for digit in 0..<digits {
                            let target = matrix(block, digit) + part.byte * count + token
                            let current = x + part.element + digit * part.width
                            if digit + 1 < part.digits {
                                vDSP_vsma(current + part.width, 1, &minusThree, current, 1, target, count, width)
                            } else if digit < part.digits {
                                vDSP_mmov(current, target, 1, width, 1, vDSP_Length(count))
                            } else {
                                vDSP_vclr(target, count, width)
                            }
                        }
                    }
                }
            }
        }

        deinit {
            weights.deallocate()
            sums.deallocate()
        }

        /// ブロックの、g(digit + 1) に掛ける行列 [バイト][トークン]
        func matrix(_ block: Int, _ digit: Int) -> Out {
            weights + (block * digits + digit) * packed * count
        }
    }

    private static func linearRows(_ matrix: GGUFMatrix, _ range: Range<Int>, _ factors: Factors, output: Out, stride: Int,
                                   scratch: Out, capacity: Int) {
        let count = factors.count, blocks = matrix.columns / elements, rowBytes = blocks * bytes
        // 1 度に計算する行の数（作業用のメモリに収まる範囲で）
        let step = max(1, min(512, capacity / (2 * packed + 2 * count + 2)))
        let packedValues = scratch, floors = packedValues + step * packed
        let products = floors + step * packed, sums = products + step * count
        let scales = sums + step * count, line = scales + step
        var first = range.lowerBound
        while first < range.upperBound {
            let rows = min(step, range.upperBound - first)
            let length = vDSP_Length(rows)
            for token in 0..<count { vDSP_vclr(output + token * stride + first, 1, length) }
            for block in 0..<blocks {
                let source = matrix.data + first * rowBytes + block * bytes
                let values = source.assumingMemoryBound(to: UInt8.self)
                for byte in 0..<packed { vDSP_vfltu8(values + byte, rowBytes, packedValues + byte, packed, length) }
                vDSP_vfltu16((source + packed).assumingMemoryBound(to: UInt16.self), rowBytes / 2, line, 1, length)
                GGUFQuant.halfTable.withUnsafeBufferPointer { table in
                    if let base = table.baseAddress { vDSP_vindex(base, line, 1, scales, 1, length) }
                }
                vDSP_vclr(sums, 1, vDSP_Length(rows * count))
                var power: Float = 1.0 / 256
                var total = Int32(rows * packed)
                for digit in 0..<digits {
                    power *= 3
                    vDSP_vsmul(packedValues, 1, &power, floors, 1, vDSP_Length(rows * packed))
                    vvfloorf(floors, floors, &total)
                    vDSP_mmul(floors, 1, factors.matrix(block, digit), 1, products, 1, length, vDSP_Length(count), vDSP_Length(packed))
                    vDSP_vadd(sums, 1, products, 1, sums, 1, vDSP_Length(rows * count))
                }
                for token in 0..<count {
                    let target = output + token * stride + first
                    var offset = -factors.sums[block * count + token]
                    vDSP_vsadd(sums + token, count, &offset, line, 1, length)
                    vDSP_vma(line, 1, scales, 1, target, 1, target, 1, length)
                }
            }
            first += rows
        }
    }
    #else
    private struct Factors {
        var input: In
        var count: Int
        var columns: Int
    }

    private static func linearRows(_ matrix: GGUFMatrix, _ range: Range<Int>, _ factors: Factors, output: Out, stride: Int,
                                   scratch: Out, capacity: Int) {
        for row in range {
            decodeRow(matrix, row: row, into: scratch)
            for token in 0..<factors.count {
                output[token * stride + row] = MiniMath.dot(scratch, factors.input + token * factors.columns, count: factors.columns)
            }
        }
    }
    #endif
}
