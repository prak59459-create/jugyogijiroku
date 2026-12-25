import Dispatch
import Foundation
#if canImport(Accelerate)
import Accelerate
#endif

/// 計算の途中の値を置く場所。最初はすべて 0。
public final class HaasBuffer: @unchecked Sendable {
    public let pointer: UnsafeMutablePointer<Float>

    public init(_ count: Int) {
        pointer = .allocate(capacity: max(count, 1))
        memset(pointer, 0, max(count, 1) * MemoryLayout<Float>.size)
    }

    deinit { pointer.deallocate() }
}

/// 文字起こしのモデルの計算に使う、行列（行優先で、すき間なく並べたもの）と長い列の演算。
/// Swift Playground は最適化なしでビルドするので、1 要素ずつのループは避けて Accelerate に任せる。Linux の試験では、同じ計算をループで行う。
public enum HaasMath {
    public typealias In = UnsafePointer<Float>
    public typealias Out = UnsafeMutablePointer<Float>

    // MARK: 行列

    /// out（rows × columns）= a（rows × inner）· b（inner × columns）
    public static func multiply(_ a: In, _ b: In, _ out: Out, rows: Int, inner: Int, columns: Int) {
        // 1 度に触るメモリがキャッシュに収まるように、行を分けて掛ける
        var row = 0
        while row < rows {
            let count = min(256, rows - row)
            let left = a + row * inner, target = out + row * columns
            #if canImport(Accelerate)
            vDSP_mmul(left, 1, b, 1, target, 1, vDSP_Length(count), vDSP_Length(columns), vDSP_Length(inner))
            #else
            if columns == 1 {
                for index in 0..<count { target[index] = MiniMath.dot(left + index * inner, b, count: inner) }
            } else {
                MiniMath.naiveGemm(
                    transA: false, transB: false, m: count, n: columns, k: inner, alpha: 1,
                    a: left, lda: inner, b: b, ldb: columns, beta: 0, c: target, ldc: columns)
            }
            #endif
            row += count
        }
    }

    /// out（columns × rows）= a（rows × columns）の転置
    static func transpose(_ a: In, rows: Int, columns: Int, into out: Out) {
        #if canImport(Accelerate)
        vDSP_mtrans(a, 1, out, 1, vDSP_Length(columns), vDSP_Length(rows))
        #else
        for row in 0..<rows {
            for column in 0..<columns { out[column * rows + row] = a[row * columns + column] }
        }
        #endif
    }

    /// rows × columns の範囲を写す。stride は、行の始まりから次の行の始まりまでの数。
    public static func copy(_ a: In, stride: Int, into out: Out, stride outStride: Int, rows: Int, columns: Int) {
        guard rows > 0, columns > 0 else { return }
        #if canImport(Accelerate)
        vDSP_mmov(a, out, vDSP_Length(columns), vDSP_Length(rows), vDSP_Length(stride), vDSP_Length(outStride))
        #else
        for row in 0..<rows { (out + row * outStride).update(from: a + row * stride, count: columns) }
        #endif
    }

    // MARK: 長い列

    /// out = a − b
    public static func subtract(_ a: In, _ b: In, _ out: Out, _ n: Int) {
        #if canImport(Accelerate)
        vDSP_vsub(b, 1, a, 1, out, 1, vDSP_Length(n))
        #else
        for i in 0..<n { out[i] = a[i] - b[i] }
        #endif
    }

    /// out = a²
    public static func square(_ a: In, _ out: Out, _ n: Int) {
        #if canImport(Accelerate)
        vDSP_vsq(a, 1, out, 1, vDSP_Length(n))
        #else
        for i in 0..<n { out[i] = a[i] * a[i] }
        #endif
    }

    /// x = 1/√x
    static func inverseSquareRoot(_ x: Out, _ n: Int) {
        #if canImport(Accelerate)
        var count = Int32(n)
        vvrsqrtf(x, x, &count)
        #else
        for i in 0..<n { x[i] = 1 / x[i].squareRoot() }
        #endif
    }

    /// x = log x
    static func logarithm(_ x: Out, _ n: Int) {
        #if canImport(Accelerate)
        var count = Int32(n)
        vvlogf(x, x, &count)
        #else
        for i in 0..<n { x[i] = Foundation.log(x[i]) }
        #endif
    }

    static func sine(_ a: In, _ out: Out, _ n: Int) {
        #if canImport(Accelerate)
        var count = Int32(n)
        vvsinf(out, a, &count)
        #else
        for i in 0..<n { out[i] = Foundation.sin(a[i]) }
        #endif
    }

    public static func cosine(_ a: In, _ out: Out, _ n: Int) {
        #if canImport(Accelerate)
        var count = Int32(n)
        vvcosf(out, a, &count)
        #else
        for i in 0..<n { out[i] = Foundation.cos(a[i]) }
        #endif
    }

    /// 0 より小さい値を 0 にする
    static func rectify(_ x: Out, _ n: Int) {
        #if canImport(Accelerate)
        var zero: Float = 0
        vDSP_vthres(x, 1, &zero, x, 1, vDSP_Length(n))
        #else
        for i in 0..<n where x[i] < 0 { x[i] = 0 }
        #endif
    }

    /// low より小さい値を low にする
    static func raise(_ x: Out, to low: Float, _ n: Int) {
        #if canImport(Accelerate)
        var low = low
        vDSP_vthr(x, 1, &low, x, 1, vDSP_Length(n))
        #else
        for i in 0..<n where x[i] < low { x[i] = low }
        #endif
    }

    /// out += a · s。a は stride ごとに読む。
    static func accumulate(_ a: In, stride: Int, _ s: Float, into out: Out, _ n: Int) {
        #if canImport(Accelerate)
        var s = s
        vDSP_vsma(a, stride, &s, out, 1, out, 1, vDSP_Length(n))
        #else
        for i in 0..<n { out[i] += a[i * stride] * s }
        #endif
    }

    /// 複素数の out += aの共役 · b。実部と虚部は別々に並べる。
    static func accumulateConjugate(_ aReal: In, _ aImaginary: In, _ bReal: In, _ bImaginary: In, into outReal: Out, _ outImaginary: Out, _ n: Int) {
        #if canImport(Accelerate)
        var a = DSPSplitComplex(realp: Out(mutating: aReal), imagp: Out(mutating: aImaginary))
        var b = DSPSplitComplex(realp: Out(mutating: bReal), imagp: Out(mutating: bImaginary))
        var old = DSPSplitComplex(realp: outReal, imagp: outImaginary), new = old
        vDSP_zvcma(&a, 1, &b, 1, &old, 1, &new, 1, vDSP_Length(n))
        #else
        for i in 0..<n {
            let real = aReal[i] * bReal[i] + aImaginary[i] * bImaginary[i], imaginary = aReal[i] * bImaginary[i] - aImaginary[i] * bReal[i]
            outReal[i] += real
            outImaginary[i] += imaginary
        }
        #endif
    }

    /// 小さい順に並べる
    public static func sort(_ x: Out, _ n: Int) {
        #if canImport(Accelerate)
        vDSP_vsort(x, vDSP_Length(n), 1)
        #else
        var values = UnsafeMutableBufferPointer(start: x, count: n)
        values.sort()
        #endif
    }

    /// stride ごとに、同じ値を n 個置く
    public static func fill(_ out: Out, _ value: Float, stride: Int, _ n: Int) {
        #if canImport(Accelerate)
        var value = value
        vDSP_vfill(&value, out, stride, vDSP_Length(n))
        #else
        for i in 0..<n { out[i * stride] = value }
        #endif
    }

    /// 作業場所に置く値の数
    static let temporaryCount = 1 << 14

    /// x = x / (1 + e⁻ʸ)。x と y が同じなら SiLU になる。temporary は temporaryCount 個分の作業場所。
    static func gate(_ x: Out, by y: In, _ n: Int, temporary: Out) {
        #if canImport(Accelerate)
        var start = 0
        while start < n {
            let length = min(temporaryCount, n - start)
            var count = Int32(length)
            vDSP_vneg(y + start, 1, temporary, 1, vDSP_Length(length))
            vvexpf(temporary, temporary, &count)
            MiniVector.shift(temporary, 1, temporary, length)
            MiniVector.divide(x + start, temporary, x + start, length)
            start += length
        }
        #else
        for i in 0..<n { x[i] /= 1 + Foundation.exp(-y[i]) }
        #endif
    }

    /// GELU（誤差関数を使う、正確な方）。
    static func gelu(_ x: Out, _ n: Int) {
        #if canImport(Accelerate)
        // max(x, 0) − |x| / 2 · erfc(|x| / √2)。erfc は Abramowitz と Stegun の近似式（誤差は 1.5e-7 まで）で求める。
        let factors: [Float] = [1.061405429, -1.453152027, 1.421413741, -0.284496736, 0.254829592, 0]
        let place = HaasBuffer(4 * min(n, temporaryCount))
        var start = 0
        while start < n {
            let length = min(temporaryCount, n - start), count = vDSP_Length(length)
            let size = place.pointer, near = size + length, rest = near + length, fall = rest + length, line = x + start
            var total = Int32(length)
            vDSP_vabs(line, 1, size, 1, count)
            MiniVector.scaleShift(size, 0.3275911 * Float(0.5).squareRoot(), 1, near, length)
            vvrecf(near, near, &total)
            factors.withUnsafeBufferPointer { vDSP_vpoly($0.baseAddress!, 1, near, 1, rest, 1, count, 5) }
            vDSP_vsq(size, 1, fall, 1, count)
            MiniVector.scale(fall, -0.5, fall, length)
            vvexpf(fall, fall, &total)
            MiniVector.multiply(rest, fall, rest, length)
            MiniVector.multiply(rest, size, rest, length)
            rectify(line, length)
            MiniVector.scaleAdd(rest, -0.5, line, line, length)
            start += length
        }
        withExtendedLifetime(place) {}
        #else
        for i in 0..<n { x[i] *= 0.5 * Float(Foundation.erfc(-Double(x[i]) * 0.5.squareRoot())) }
        #endif
    }

    /// GELU（tanh で近づけた方）。
    static func quickGelu(_ x: Out, _ n: Int) {
        let place = HaasBuffer(n), line = place.pointer
        square(x, line, n)
        MiniVector.scaleShift(line, 0.044715, 1, line, n)
        MiniVector.multiply(line, x, line, n)
        MiniVector.scale(line, (2 / Float.pi).squareRoot(), line, n)
        MiniVector.tanh(line, line, n)
        MiniVector.shift(line, 1, line, n)
        MiniVector.multiply(x, line, x, n)
        MiniVector.scale(x, 0.5, x, n)
        withExtendedLifetime(place) {}
    }

    /// out = log(1 + eᵃ)。temporary は n 個分の作業場所。
    static func softplus(_ a: In, _ out: Out, _ n: Int, temporary: Out) {
        #if canImport(Accelerate)
        // 大きな値でもあふれないように、max(a, 0) + log(1 + e^−|a|) で求める
        var count = Int32(n)
        var zero: Float = 0
        vDSP_vnabs(a, 1, temporary, 1, vDSP_Length(n))
        vvexpf(temporary, temporary, &count)
        vvlog1pf(temporary, temporary, &count)
        vDSP_vthres(a, 1, &zero, out, 1, vDSP_Length(n))
        MiniVector.add(out, temporary, out, n)
        #else
        for i in 0..<n { out[i] = max(a[i], 0) + Foundation.log1p(Foundation.exp(-abs(a[i]))) }
        #endif
    }

    /// 行ごとに、合計が 1 の割合に変える
    static func softmax(_ a: Out, rows: Int, columns: Int) {
        for row in 0..<rows {
            let line = a + row * columns
            MiniVector.shift(line, -MiniVector.maximum(line, columns), line, columns)
        }
        MiniVector.exp(a, a, rows * columns)
        for row in 0..<rows {
            let line = a + row * columns
            MiniVector.scale(line, 1 / MiniVector.sum(line, columns), line, columns)
        }
    }

    /// out[i] = Σ kernel[k] · a[i + k]。a は n + taps − 1 個。
    static func correlate(_ a: In, _ kernel: In, taps: Int, _ out: Out, _ n: Int) {
        #if canImport(Accelerate)
        vDSP_conv(a, 1, kernel, 1, out, 1, vDSP_Length(n), vDSP_Length(taps))
        #else
        for i in 0..<n {
            var sum: Float = 0
            for k in 0..<taps { sum += kernel[k] * a[i + k] }
            out[i] = sum
        }
        #endif
    }

    /// いちばん大きい値の番号
    public static func indexOfMaximum(_ a: In, _ n: Int) -> Int {
        #if canImport(Accelerate)
        var value: Float = 0
        var index: vDSP_Length = 0
        vDSP_maxvi(a, 1, &value, &index, vDSP_Length(n))
        return Int(index)
        #else
        var best = 0
        for i in 1..<max(n, 1) where a[i] > a[best] { best = i }
        return best
        #endif
    }

    // MARK: 重みを Float に戻す

    /// 半精度の値を Float に戻す
    static func unpackHalf(_ source: UnsafeRawPointer, count: Int, into out: Out) {
        #if canImport(Accelerate)
        // 16 ビットの並びを番号とみなして、変換の表を引く
        let bits = source.assumingMemoryBound(to: UInt16.self)
        let index = Out.allocate(capacity: temporaryCount)
        defer { index.deallocate() }
        GGUFQuant.halfTable.withUnsafeBufferPointer { table in
            var start = 0
            while start < count {
                let length = min(temporaryCount, count - start)
                vDSP_vfltu16(bits + start, 1, index, 1, vDSP_Length(length))
                vDSP_vindex(table.baseAddress!, index, 1, out + start, 1, vDSP_Length(length))
                start += length
            }
        }
        #else
        GGUFQuant.halfToFloat(source, count: count, into: out)
        #endif
    }

    /// Q8_0 の重み（32 個ごとに、半精度の倍率 1 つと 8 ビットの整数 32 個）を Float に戻す
    static func unpackQ8(_ source: UnsafeRawPointer, count: Int, into out: Out) {
        #if canImport(Accelerate)
        let blockBytes = 34, group = 512
        let blocks = count / 32
        let index = Out.allocate(capacity: group), scales = Out.allocate(capacity: group)
        defer {
            index.deallocate()
            scales.deallocate()
        }
        GGUFQuant.halfTable.withUnsafeBufferPointer { table in
            var start = 0
            while start < blocks {
                let length = vDSP_Length(min(group, blocks - start))
                let from = source + start * blockBytes, target = out + start * 32
                vDSP_vfltu16(from.assumingMemoryBound(to: UInt16.self), vDSP_Stride(blockBytes / 2), index, 1, length)
                vDSP_vindex(table.baseAddress!, index, 1, scales, 1, length)
                let integers = (from + 2).assumingMemoryBound(to: Int8.self)
                for place in 0..<32 {
                    vDSP_vflt8(integers + place, vDSP_Stride(blockBytes), target + place, 32, length)
                    vDSP_vmul(target + place, 32, scales, 1, target + place, 32, length)
                }
                start += group
            }
        }
        #else
        for block in 0..<count / 32 {
            let from = source + block * 34, target = out + block * 32
            let scale = GGUFQuant.half(from.loadUnaligned(as: UInt16.self))
            for place in 0..<32 { target[place] = Float((from + 2 + place).load(as: Int8.self)) * scale }
        }
        #endif
    }

    // MARK: スレッド

    /// 0..<count の仕事を、手の空いたスレッドから順に行う。スレッドは places の数だけ使い、それぞれが自分の作業場所を使い回す。
    static func parallel<Place>(_ count: Int, places: [Place], work: (Int, Place) -> Void) {
        guard count > 0, !places.isEmpty else { return }
        let counter = Counter(count)
        DispatchQueue.concurrentPerform(iterations: min(count, places.count)) { thread in
            while let index = counter.next() { work(index, places[thread]) }
        }
    }

    static func parallel(_ count: Int, work: (Int) -> Void) {
        parallel(count, places: Array(repeating: (), count: threads)) { index, _ in work(index) }
    }

    /// 0..<count の結果を、いくつかのスレッドで作って並べる
    public static func map<Value>(_ count: Int, _ make: (Int) -> Value) -> [Value] {
        let results = UnsafeMutablePointer<Value?>.allocate(capacity: max(count, 1))
        results.initialize(repeating: nil, count: count)
        defer {
            results.deinitialize(count: count)
            results.deallocate()
        }
        parallel(count) { results[$0] = make($0) }
        return (0..<count).compactMap { results[$0] }
    }

    static var threads: Int { max(1, ProcessInfo.processInfo.activeProcessorCount) }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private let end: Int
        private var value = 0

        init(_ end: Int) { self.end = end }

        func next() -> Int? {
            lock.lock()
            defer { lock.unlock() }
            guard value < end else { return nil }
            value += 1
            return value - 1
        }
    }
}
