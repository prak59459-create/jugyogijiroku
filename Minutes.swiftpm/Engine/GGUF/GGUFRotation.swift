import Foundation

/// 重みを回転したまま置いてあるモデル（Ternary Bonsai 2）の、入力の直し方。
///
/// 重みを 3 つの値だけに減らしても答えが崩れにくいように、元の行列 W を W · D · H の形で置いてある。
/// D は列ごとの符号（+1 か −1）、H は blockSize 個ずつのアダマール変換 ÷ √blockSize で、どちらも 2 回掛けると元に戻る。
/// - 掛け算: 入力に D、H の順に掛けてから、置いてある行列を掛ける（W · x = (W·D·H) · (H·D·x)）
/// - 埋め込みの表: 取り出した行に H、D の順に掛けると、元の行になる
public final class GGUFRotation {
    public typealias In = UnsafePointer<Float>
    public typealias Out = UnsafeMutablePointer<Float>

    /// DeltaNet の出力の射影の入力。バリューのヘッドは [組 r][キーのヘッド k] の順に計算するが、行列は [k][r] の順で受け取る
    public struct Heads: Equatable {
        /// ヘッドの大きさ・キーのヘッドの数・1 つのキーのヘッドを使うバリューのヘッドの数
        public var size: Int
        public var keys: Int
        public var repeats: Int
    }

    let blockSize: Int
    public let columns: Int
    public let heads: Heads?
    /// 列ごとの符号（+1 か −1）
    public let signs: Out
    /// blockSize 個の変換は、side × rest の行列の左から side × side、右から rest × rest の変換を掛けるのと同じ（blockSize = side × rest）
    private let side: Int, rest: Int
    private let left: Out, right: Out

    init(blockSize: Int, signs values: [Int8], heads: Heads? = nil) {
        self.blockSize = blockSize
        self.heads = heads
        columns = values.count
        signs = .allocate(capacity: max(values.count, 1))
        for (index, value) in values.enumerated() { signs[index] = Float(value) }
        let bits = blockSize.trailingZeroBitCount
        side = 1 << ((bits + 1) / 2)
        rest = 1 << (bits / 2)
        left = Self.hadamard(side)
        right = Self.hadamard(rest)
    }

    deinit {
        signs.deallocate()
        left.deallocate()
        right.deallocate()
    }

    /// size × size のアダマール行列 ÷ √size（i 行 j 列の符号は、i と j の両方で立っているビットの数が奇数なら負）
    private static func hadamard(_ size: Int) -> Out {
        let matrix = Out.allocate(capacity: size * size)
        let value = 1 / Float(size).squareRoot()
        for row in 0..<size {
            for column in 0..<size { matrix[row * size + column] = (row & column).nonzeroBitCount % 2 == 0 ? value : -value }
        }
        return matrix
    }

    /// 掛け算の前の入力（count 行 × columns）を回転して out に書く（out は x と別の場所）
    func rotate(_ x: In, count: Int, into out: Out) {
        let work = Out.allocate(capacity: blockSize)
        defer { work.deallocate() }
        for row in 0..<count {
            let target = out + row * columns
            if let heads {
                group(x + row * columns, heads, into: target)
                MiniVector.multiply(target, signs, target, columns)
            } else {
                MiniVector.multiply(x + row * columns, signs, target, columns)
            }
            transform(target, work: work)
        }
    }

    /// 埋め込みの表から取り出した 1 行を、元の行に戻す（その場で）
    public func restore(_ row: Out) {
        let work = Out.allocate(capacity: blockSize)
        defer { work.deallocate() }
        transform(row, work: work)
        MiniVector.multiply(row, signs, row, columns)
    }

    /// [r][k] の順のヘッドを、[k][r] の順に写す
    private func group(_ x: In, _ heads: Heads, into out: Out) {
        for key in 0..<heads.keys {
            for index in 0..<heads.repeats {
                (out + (key * heads.repeats + index) * heads.size).update(from: x + (index * heads.keys + key) * heads.size, count: heads.size)
            }
        }
    }

    /// blockSize 個ずつ、H を掛ける（その場で）
    private func transform(_ x: Out, work: Out) {
        for start in stride(from: 0, to: columns, by: blockSize) {
            let block = x + start
            MiniMath.gemm(transA: false, transB: false, m: side, n: rest, k: side, alpha: 1,
                          a: left, lda: side, b: block, ldb: rest, beta: 0, c: work, ldc: rest)
            MiniMath.gemm(transA: false, transB: false, m: side, n: rest, k: rest, alpha: 1,
                          a: work, lda: rest, b: right, ldb: rest, beta: 0, c: block, ldc: rest)
        }
    }
}
