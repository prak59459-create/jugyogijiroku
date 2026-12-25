import Foundation

/// 部屋の響きを弱める。
/// 響きは、少し前の音が残ったもの。そこで、前の 0.4 秒の音から予想できる分を、周波数ごとに引く（WPE という方法）。
enum HaasEcho {
    /// 予想に使う、前の音のコマの数（1 コマは 10 ミリ秒）
    private static let taps = 40
    /// 今の声まで引いてしまわないように、これより近いコマは使わない
    private static let delay = 3
    /// 響きを引いた後の強さで重みを付け直して、くり返す数
    private static let rounds = 2
    /// 静かな所ほど重く見る。平均の強さのこの割合より静かな所は、同じ重さにする。
    private static let quiet: Float = 0.01
    /// 求まる値が大きくなりすぎないように、方程式の対角に足す割合
    private static let damping: Float = 0.001
    /// これより短い音（コマの数）では、響き方が分からない
    static let shortest = 4 * taps

    /// spectrum は、コマ × 周波数の数の 2 倍（前半が実部、後半が虚部）。その場で書き換える。
    static func weaken(_ spectrum: HaasMath.Out, frames: Int, frequencies: Int) {
        guard frames >= shortest else { return }
        let lines = 2 * frequencies, lead = delay + taps - 1, length = lead + frames
        // 周波数ごとに、時刻の順に並べる。heard は元の音で、頭には、まだ音がない時の 0 を置く。clear は響きを引いた後の音。
        let clear = HaasBuffer(lines * frames), heard = HaasBuffer(lines * length)
        HaasMath.transpose(spectrum, rows: frames, columns: lines, into: clear.pointer)
        HaasMath.copy(clear.pointer, stride: frames, into: heard.pointer + lead, stride: length, rows: lines, columns: frames)
        let equations = Equations(unknowns: taps, count: frequencies), place = Place(frames: frames)
        for _ in 0..<rounds {
            for frequency in 0..<frequencies {
                weigh(clear.pointer + frequency * frames, clear.pointer + (frequencies + frequency) * frames, place, frames)
                gather(heard.pointer + frequency * length, heard.pointer + (frequencies + frequency) * length, lead: lead, place, frames)
                equations.set(frequency, place.real.pointer, place.imaginary.pointer)
            }
            equations.solve(damping: damping)
            for frequency in 0..<frequencies {
                equations.read(frequency, place.realFilter.pointer, place.imaginaryFilter.pointer)
                let real = heard.pointer + frequency * length, imaginary = heard.pointer + (frequencies + frequency) * length
                let clearReal = clear.pointer + frequency * frames, clearImaginary = clear.pointer + (frequencies + frequency) * frames
                /// target = target + sign × source に filter を掛けて足し合わせたもの
                func add(_ source: HaasMath.In, _ filter: HaasBuffer, _ sign: Float, to target: HaasMath.Out) {
                    HaasMath.correlate(source, filter.pointer, taps: taps, place.line.pointer, frames)
                    MiniVector.scaleAdd(place.line.pointer, sign, target, target, frames)
                }
                clearReal.update(from: real + lead, count: frames)
                clearImaginary.update(from: imaginary + lead, count: frames)
                add(real, place.realFilter, 1, to: clearReal)
                add(imaginary, place.imaginaryFilter, -1, to: clearReal)
                add(imaginary, place.realFilter, 1, to: clearImaginary)
                add(real, place.imaginaryFilter, 1, to: clearImaginary)
            }
        }
        HaasMath.transpose(clear.pointer, rows: lines, columns: frames, into: spectrum)
        withExtendedLifetime((clear, heard, place)) {}
    }

    /// 1 つの周波数の計算に使う場所。前の音の taps 行と、今の音の 1 行を並べる。
    private final class Place {
        let weights: HaasBuffer, line: HaasBuffer
        /// 前の音と今の音に重みを掛けたもの（行 × コマ）と、その転置
        let reals: HaasBuffer, imaginaries: HaasBuffer, turnedReals: HaasBuffer, turnedImaginaries: HaasBuffer
        /// 行どうしを掛けて足し合わせたもの
        let real: HaasBuffer, imaginary: HaasBuffer, extra: HaasBuffer
        let realFilter: HaasBuffer, imaginaryFilter: HaasBuffer

        init(frames: Int) {
            let rows = taps + 1
            (weights, line) = (HaasBuffer(frames), HaasBuffer(frames))
            (reals, imaginaries) = (HaasBuffer(rows * frames), HaasBuffer(rows * frames))
            (turnedReals, turnedImaginaries) = (HaasBuffer(rows * frames), HaasBuffer(rows * frames))
            (real, imaginary, extra) = (HaasBuffer(rows * rows), HaasBuffer(rows * rows), HaasBuffer(rows * rows))
            (realFilter, imaginaryFilter) = (HaasBuffer(taps), HaasBuffer(taps))
        }
    }

    /// weights = 1 / √強さ
    private static func weigh(_ real: HaasMath.In, _ imaginary: HaasMath.In, _ place: Place, _ frames: Int) {
        let weights = place.weights.pointer
        HaasMath.square(real, weights, frames)
        HaasMath.square(imaginary, place.line.pointer, frames)
        MiniVector.add(weights, place.line.pointer, weights, frames)
        MiniVector.shift(weights, quiet * MiniVector.mean(weights, frames) + 1e-20, weights, frames)
        HaasMath.inverseSquareRoot(weights, frames)
    }

    /// 前の音どうしと、前の音と今の音が、どれくらい似ているか（複素数の行列）を、real と imaginary に入れる
    private static func gather(_ real: HaasMath.In, _ imaginary: HaasMath.In, lead: Int, _ place: Place, _ frames: Int) {
        let rows = taps + 1
        for row in 0..<rows {
            // 0 行目がいちばん前の音で、最後の行が今の音
            let start = row < taps ? row : lead
            MiniVector.multiply(real + start, place.weights.pointer, place.reals.pointer + row * frames, frames)
            MiniVector.multiply(imaginary + start, place.weights.pointer, place.imaginaries.pointer + row * frames, frames)
        }
        HaasMath.transpose(place.reals.pointer, rows: rows, columns: frames, into: place.turnedReals.pointer)
        HaasMath.transpose(place.imaginaries.pointer, rows: rows, columns: frames, into: place.turnedImaginaries.pointer)
        func multiply(_ a: HaasBuffer, _ b: HaasBuffer, _ out: HaasBuffer) {
            HaasMath.multiply(a.pointer, b.pointer, out.pointer, rows: rows, inner: frames, columns: rows)
        }
        multiply(place.reals, place.turnedReals, place.real)
        multiply(place.imaginaries, place.turnedImaginaries, place.extra)
        MiniVector.add(place.real.pointer, place.extra.pointer, place.real.pointer, rows * rows)
        // 虚部は、実部と虚部を掛けたものから、その転置を引いたもの
        multiply(place.imaginaries, place.turnedReals, place.extra)
        HaasMath.transpose(place.extra.pointer, rows: rows, columns: rows, into: place.imaginary.pointer)
        HaasMath.subtract(place.extra.pointer, place.imaginary.pointer, place.imaginary.pointer, rows * rows)
    }

    /// 同じ大きさの複素数の連立方程式を、count 個まとめて解く。
    /// 1 つずつ解くと Accelerate を呼ぶ回数が増えて遅いので、行列の同じ場所の値を、全部の式の分だけ並べて置く。
    private final class Equations {
        private let unknowns: Int, count: Int
        private let real: HaasBuffer, imaginary: HaasBuffer
        /// −1 / 対角
        private let inverse: HaasBuffer
        private let realAnswer: HaasBuffer, imaginaryAnswer: HaasBuffer
        private let line: HaasBuffer, realFactor: HaasBuffer, imaginaryFactor: HaasBuffer
        private var size: Int { unknowns + 1 }

        init(unknowns: Int, count: Int) {
            (self.unknowns, self.count) = (unknowns, count)
            let all = (unknowns + 1) * (unknowns + 1) * count
            (real, imaginary, inverse) = (HaasBuffer(all), HaasBuffer(all), HaasBuffer(unknowns * count))
            (realAnswer, imaginaryAnswer) = (HaasBuffer(unknowns * count), HaasBuffer(unknowns * count))
            (line, realFactor, imaginaryFactor) = (HaasBuffer(count), HaasBuffer(count), HaasBuffer(count))
        }

        /// number 番目の式の、行列と、最後の列に置いた右辺を入れる
        func set(_ number: Int, _ realValues: HaasMath.In, _ imaginaryValues: HaasMath.In) {
            HaasMath.copy(realValues, stride: 1, into: real.pointer + number, stride: count, rows: size * size, columns: 1)
            HaasMath.copy(imaginaryValues, stride: 1, into: imaginary.pointer + number, stride: count, rows: size * size, columns: 1)
        }

        /// number 番目の答え（符号を逆にして、共役にしたもの）
        func read(_ number: Int, _ realValues: HaasMath.Out, _ imaginaryValues: HaasMath.Out) {
            HaasMath.copy(realAnswer.pointer + number, stride: count, into: realValues, stride: 1, rows: unknowns, columns: 1)
            HaasMath.copy(imaginaryAnswer.pointer + number, stride: count, into: imaginaryValues, stride: 1, rows: unknowns, columns: 1)
        }

        /// 行列は対角をはさんで共役なので、右上の半分だけを使う
        func solve(damping: Float) {
            let real = self.real.pointer, imaginary = self.imaginary.pointer, inverse = self.inverse.pointer
            let count = self.count, unknowns = self.unknowns, size = self.size
            // 対角の平均の damping 倍を、対角に足す
            MiniVector.fillZero(line.pointer, count)
            for row in 0..<unknowns { MiniVector.add(line.pointer, real + row * (size + 1) * count, line.pointer, count) }
            MiniVector.scaleShift(line.pointer, damping / Float(unknowns), 1e-20, line.pointer, count)
            for row in 0..<unknowns {
                let diagonal = real + row * (size + 1) * count
                MiniVector.add(diagonal, line.pointer, diagonal, count)
            }
            for pivot in 0..<unknowns {
                let top = pivot * size * count, inverted = inverse + pivot * count
                HaasMath.fill(line.pointer, -1, stride: 1, count)
                MiniVector.divide(line.pointer, real + top + pivot * count, inverted, count)
                for row in pivot + 1..<unknowns {
                    MiniVector.multiply(real + top + row * count, inverted, realFactor.pointer, count)
                    MiniVector.multiply(imaginary + top + row * count, inverted, imaginaryFactor.pointer, count)
                    let start = row * size * count
                    for column in row...unknowns {
                        let place = start + column * count, above = top + column * count
                        HaasMath.accumulateConjugate(
                            realFactor.pointer, imaginaryFactor.pointer, real + above, imaginary + above, into: real + place, imaginary + place, count)
                    }
                }
            }
            for row in stride(from: unknowns - 1, through: 0, by: -1) {
                let start = row * size * count, last = start + unknowns * count
                let realTarget = realAnswer.pointer + row * count, imaginaryTarget = imaginaryAnswer.pointer + row * count
                realTarget.update(from: real + last, count: count)
                MiniVector.scale(imaginary + last, -1, imaginaryTarget, count)
                for column in row + 1..<unknowns {
                    let place = start + column * count
                    HaasMath.accumulateConjugate(
                        real + place, imaginary + place, realAnswer.pointer + column * count, imaginaryAnswer.pointer + column * count,
                        into: realTarget, imaginaryTarget, count)
                }
                MiniVector.multiply(realTarget, inverse + row * count, realTarget, count)
                MiniVector.multiply(imaginaryTarget, inverse + row * count, imaginaryTarget, count)
            }
        }
    }
}
