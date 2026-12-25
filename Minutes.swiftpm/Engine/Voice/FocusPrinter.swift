import Foundation

/// 声から、文字起こしのモデルに「この人の声を追って」と伝えるための 192 個の数を作るモデル ReDimNet2-B6（Palabra.ai）。
/// 文字起こしのモデル Haas は、これで作った声紋を渡して練習してあるので、VoicePrinter の声紋は代わりにならない。
/// 途中の値は、[チャンネル][周波数][時刻] か [周波数][チャンネル][時刻] の順に並べ、時刻の向きにまとめて計算する。
public final class FocusPrinter: @unchecked Sendable {
    public typealias In = UnsafePointer<Float>
    public typealias Out = UnsafeMutablePointer<Float>

    public static let size = 192
    public static let sampleRate = 16_000
    /// 見る長さ（秒）
    public static let longest = 4.0
    /// これより短い声からは作らない
    public static let shortest = 1.0

    private static let window = 400, hop = 160, frequencies = 256
    /// 声の出口の幅と、平均を取る重みを決める所の幅
    private static let exit = 224, narrow = 128
    /// 時刻の前後を混ぜる幅
    private static let kernels = [7, 19, 31, 59]
    private static let heads = 4

    /// 使う時にファイルから Float に戻す
    private let weights: HaasWeights
    private let bands: Int
    private let channels: Int
    /// 段ごとの、繰り返す回数と、チャンネルの数
    private let blocks: [Int]
    private let widths: [Int]
    /// 段ごとの、時刻の向きに見る所の幅
    private let hidden: [Int]
    /// 段ごとの、周波数と時刻を間引く間隔
    private let bandSteps: [Int]
    private let timeSteps: [Int]
    private let transform: HaasBuffer

    public init(url: URL) throws {
        let file = try GGUFFile.open(url)
        guard file.architecture == "redimnet2" else { throw GGUFError.unsupportedArchitecture(file.architecture) }
        func list(_ name: String) throws -> [Int] {
            guard let values = file.metadata["redimnet2." + name]?.intArray, values.count == 6 else { throw GGUFError.missingMetadata("redimnet2." + name) }
            return values
        }
        guard let bands = file.int("redimnet2.bands"), let channels = file.int("redimnet2.channels") else { throw GGUFError.missingMetadata("redimnet2.bands") }
        self.bands = bands
        self.channels = channels
        blocks = try list("blocks")
        widths = try list("widths")
        hidden = try list("hidden")
        bandSteps = try list("band_steps")
        timeSteps = try list("time_steps")
        weights = try HaasWeights(url: url, file: file)
        transform = FocusPrinter.makeTransform()
    }

    // MARK: 声紋を作る

    /// いくつかの声から作った声紋を平均した、長さが 1 の 192 個の数。どれも短すぎる時は nil。
    public func callAsFunction(_ voices: [ArraySlice<Float>], checkpoint: () throws -> Void = {}) throws -> [Float]? {
        var sum = [Float](repeating: 0, count: FocusPrinter.size), count = 0
        for voice in voices {
            try checkpoint()
            guard let print = try self(voice) else { continue }
            for index in sum.indices { sum[index] += print[index] }
            count += 1
        }
        return count > 0 ? VoiceGroups.unit(sum) : nil
    }

    /// 16kHz、モノラルの声から作る、長さが 1 の 192 個の数。短すぎる時は nil。
    public func callAsFunction(_ samples: ArraySlice<Float>) throws -> [Float]? {
        let rate = Double(FocusPrinter.sampleRate)
        guard Double(samples.count) >= FocusPrinter.shortest * rate else { return nil }
        let (sound, frames) = try spectrogram(samples.prefix(Int(FocusPrinter.longest * rate)))
        var bands = self.bands, channels = self.channels
        let rows = bands * channels
        var outputs = [try group(turn(try enter(sound, frames), channels, bands, frames), "stem.group", frames)]
        for stage in blocks.indices {
            let name = "\(stage).", width = widths[stage], bandStep = bandSteps[stage], timeStep = timeSteps[stage]
            let mixed = try mix(outputs, name + "mixture", frames)
            var x = try thin(
                mixed, name + "enter", channels: channels, bands: bands, frames: frames, width: width, bandStep: bandStep, timeStep: timeStep)
            bands /= bandStep
            channels *= bandStep
            let short = frames / timeStep
            for number in 0..<blocks[stage] { x = try block(x, name + "\(number).", width, bands * short, line: short) }
            if width != channels { x = try multiply(name + "leave", x, rows: channels, inner: width, columns: bands * short) }
            let seen = try along(turn(x, channels, bands, short), name, rows: rows, hidden: hidden[stage], frames: short)
            outputs.append(try group(stretch(seen, by: timeStep, rows * short), name + "group", frames))
        }
        let all = try mix(outputs, "mixture", frames)
        let last = try multiply("head", turn(all, bands, channels, frames), rows: FocusPrinter.exit, inner: channels, columns: bands * frames)
        return try finish(last, rows: FocusPrinter.exit * bands, frames)
    }

    /// 重みを掛けて、足す値があれば足す
    private func multiply(_ name: String, _ x: HaasBuffer, rows: Int, inner: Int, columns: Int, hasBias: Bool = true) throws -> HaasBuffer {
        let weight = try weights.values(name + ".weight", count: rows * inner), result = HaasBuffer(rows * columns)
        let bias = hasBias ? try weights.vector(name + ".bias", count: rows) : nil
        // 行を分けて、いくつかのスレッドで掛ける
        let group = 48
        HaasMath.parallel((rows + group - 1) / group) { part in
            let first = part * group, count = min(group, rows - first), out = result.pointer + first * columns
            HaasMath.multiply(weight.pointer + first * inner, x.pointer, out, rows: count, inner: inner, columns: columns)
            guard let bias else { return }
            for row in 0..<count { MiniVector.shift(out + row * columns, bias[first + row], out + row * columns, columns) }
        }
        withExtendedLifetime((weight, x)) {}
        return result
    }

    // MARK: 音を高さに分ける

    /// 25 ミリ秒ごとの、72 の高さの音の強さ（対数）。高さごとの平均は 0 にする。
    private func spectrogram(_ samples: ArraySlice<Float>) throws -> (values: HaasBuffer, frames: Int) {
        let window = FocusPrinter.window, hop = FocusPrinter.hop, frequencies = FocusPrinter.frequencies, count = samples.count
        // 音の大きさをそろえて、高い音を強める。両端には 0 を置く。
        let sound = HaasBuffer(count), line = HaasBuffer(count + hop), first = line.pointer + hop / 2
        samples.withUnsafeBufferPointer { samples in
            let source = samples.baseAddress!
            MiniVector.shift(source, -MiniVector.mean(source, count), sound.pointer, count)
        }
        let strength = (MiniMath.sumOfSquares(sound.pointer, count: count) / Float(count)).squareRoot()
        MiniVector.scale(sound.pointer, 1 / (strength + 1e-10), sound.pointer, count)
        MiniVector.scaleAdd(sound.pointer, -0.97, sound.pointer + 1, first + 1, count - 1)
        first[0] = sound.pointer[0] - 0.97 * sound.pointer[1]

        let all = (count + hop - window) / hop + 1
        let pieces = HaasBuffer(all * window), waves = HaasBuffer(all * 2 * frequencies), power = HaasBuffer(all * frequencies)
        HaasMath.copy(line.pointer, stride: hop, into: pieces.pointer, stride: window, rows: all, columns: window)
        HaasMath.multiply(pieces.pointer, transform.pointer, waves.pointer, rows: all, inner: window, columns: 2 * frequencies)
        HaasMath.square(waves.pointer, waves.pointer, all * 2 * frequencies)
        for frame in 0..<all {
            let from = waves.pointer + frame * 2 * frequencies
            MiniVector.add(from, from + frequencies, power.pointer + frame * frequencies, frequencies)
        }
        let least: Float = 1e-8
        HaasMath.raise(power.pointer, to: least, all * frequencies)
        let turned = HaasBuffer(all * frequencies), heights = HaasBuffer(bands * all)
        HaasMath.transpose(power.pointer, rows: all, columns: frequencies, into: turned.pointer)
        let filters = try weights.vector("filters", count: bands * frequencies)
        HaasMath.multiply(filters, turned.pointer, heights.pointer, rows: bands, inner: frequencies, columns: all)
        HaasMath.raise(heights.pointer, to: least, bands * all)
        MiniVector.shift(heights.pointer, least, heights.pointer, bands * all)
        HaasMath.logarithm(heights.pointer, bands * all)
        for band in 0..<bands {
            let row = heights.pointer + band * all
            MiniVector.shift(row, -MiniVector.mean(row, all), row, all)
        }
        // 時刻を 4 つずつまとめる段があるので、余りは使わない
        let frames = all / 4 * 4, result = HaasBuffer(bands * frames)
        HaasMath.copy(heights.pointer, stride: all, into: result.pointer, stride: frames, rows: bands, columns: frames)
        withExtendedLifetime((sound, line, pieces, waves, power, turned, heights)) {}
        return (result, frames)
    }

    /// 25 ミリ秒の音に窓を掛けて、周波数ごとの cos と sin の成分に変える行列
    private static func makeTransform() -> HaasBuffer {
        let size = 2 * frequencies, buffer = HaasBuffer(window * size)
        let circle: [(cos: Float, sin: Float)] = (0..<size).map { step in
            let angle = 2 * Double.pi * Double(step) / Double(size)
            return (Float(cos(angle)), Float(sin(angle)))
        }
        for sample in 0..<window {
            let shape = Float(0.54 - 0.46 * cos(2 * Double.pi * Double(sample) / Double(window - 1)))
            let row = buffer.pointer + sample * size
            for frequency in 0..<frequencies {
                let point = circle[(sample * frequency) % size]
                row[frequency] = shape * point.cos
                row[frequencies + frequency] = shape * point.sin
            }
        }
        return buffer
    }

    // MARK: 周波数と時刻の、近くどうしを混ぜる

    /// 最初の段。3 × 3 の窓の 9 か所を並べて、64 のチャンネルに変える。
    private func enter(_ sound: HaasBuffer, _ frames: Int) throws -> HaasBuffer {
        let line = frames + 2, count = bands * frames
        let padded = HaasBuffer((bands + 2) * line), windows = HaasBuffer(9 * count)
        HaasMath.copy(sound.pointer, stride: frames, into: padded.pointer + line + 1, stride: line, rows: bands, columns: frames)
        for tap in 0..<9 {
            HaasMath.copy(
                padded.pointer + tap / 3 * line + tap % 3, stride: line, into: windows.pointer + tap * count, stride: frames, rows: bands, columns: frames)
        }
        let result = try multiply("stem", windows, rows: channels, inner: 9, columns: count)
        try normalize(result, "stem.norm", rows: channels, columns: count)
        withExtendedLifetime((sound, padded)) {}
        return result
    }

    /// 周波数と時刻を間引きながら、チャンネルの数を変える。x は [周波数][チャンネル][時刻]、結果は [チャンネル][周波数][時刻]。
    private func thin(
        _ x: HaasBuffer, _ name: String, channels: Int, bands: Int, frames: Int, width: Int, bandStep: Int, timeStep: Int
    ) throws -> HaasBuffer {
        // チャンネルは、いくつかの組に分かれていて、組の中だけを見る
        var groups = channels, rest = width
        while rest > 0 { (groups, rest) = (rest, groups % rest) }
        let each = channels / groups, window = bandStep * timeStep, taps = each * window
        let weight = try weights.vector(name + ".weight", count: width * taps), bias = try weights.vector(name + ".bias", count: width)
        let rows = bands / bandStep, columns = frames / timeStep
        let result = HaasBuffer(width * rows * columns)
        HaasMath.parallel(width) { output in
            let first = output / (width / groups) * each, out = result.pointer + output * rows * columns
            HaasMath.fill(out, bias[output], stride: 1, rows * columns)
            for row in 0..<rows {
                for tap in 0..<taps {
                    let band = row * bandStep + tap % window / timeStep, channel = first + tap / window
                    let source = x.pointer + (band * channels + channel) * frames + tap % timeStep
                    HaasMath.accumulate(source, stride: timeStep, weight[output * taps + tap], into: out + row * columns, columns)
                }
            }
        }
        withExtendedLifetime(x) {}
        return result
    }

    /// チャンネルごとに近くを混ぜることと、チャンネルどうしを混ぜることを 2 回ずつして、元の値に足す
    private func block(_ x: HaasBuffer, _ name: String, _ width: Int, _ count: Int, line: Int) throws -> HaasBuffer {
        let first = try multiply(name + "mix1", try blend(x, name + "taps1", width, count, line: line), rows: width, inner: width, columns: count)
        let scale = try weights.vector(name + "norm.scale", count: width), shift = try weights.vector(name + "norm.shift", count: width)
        HaasMath.rectify(first.pointer, width * count)
        for channel in 0..<width {
            let row = first.pointer + channel * count
            MiniVector.scaleShift(row, scale[channel], shift[channel], row, count)
        }
        let second = try multiply(name + "mix2", try blend(first, name + "taps2", width, count, line: line), rows: width, inner: width, columns: count)
        MiniMath.add(x.pointer, into: second.pointer, count: width * count)
        HaasMath.rectify(second.pointer, width * count)
        withExtendedLifetime((x, first)) {}
        return second
    }

    /// チャンネルごとの 3 × 3 の畳み込み。line は時刻の数。
    private func blend(_ x: HaasBuffer, _ name: String, _ width: Int, _ count: Int, line frames: Int) throws -> HaasBuffer {
        let taps = try weights.vector(name, count: width * 9), result = HaasBuffer(width * count)
        let bands = count / frames, line = frames + 2, length = bands * line - 2
        // まわりに 0 を置いた 1 チャンネル分と、足していく場所
        let places = (0..<min(HaasMath.threads, width)).map { _ in (HaasBuffer((bands + 2) * line), HaasBuffer(bands * line)) }
        HaasMath.parallel(width, places: places) { channel, place in
            let (padded, sum) = place
            HaasMath.copy(
                x.pointer + channel * count, stride: frames, into: padded.pointer + line + 1, stride: line, rows: bands, columns: frames)
            MiniVector.fillZero(sum.pointer, length)
            for tap in 0..<9 {
                HaasMath.accumulate(padded.pointer + tap / 3 * line + tap % 3, stride: 1, taps[channel * 9 + tap], into: sum.pointer, length)
            }
            HaasMath.copy(sum.pointer, stride: line, into: result.pointer + channel * count, stride: frames, rows: bands, columns: frames)
        }
        withExtendedLifetime((x, places)) {}
        return result
    }

    // MARK: 時刻の向きに見る

    /// 周波数とチャンネルを 1 列にまとめて細くし、時刻の前後と全体を見てから、元の値に足す
    private func along(_ x: HaasBuffer, _ name: String, rows: Int, hidden: Int, frames: Int) throws -> HaasBuffer {
        let count = hidden * frames
        let y = try multiply(name + "narrow", x, rows: hidden, inner: rows, columns: frames)
        try normalize(y, name + "narrow.norm", rows: hidden, columns: frames)
        for (number, kernel) in FocusPrinter.kernels.enumerated() {
            let taps = try weights.vector(name + "time\(number).taps", count: hidden * kernel)
            let shift = try weights.vector(name + "time\(number).shift", count: hidden)
            let line = HaasBuffer(frames + kernel - 1), mixed = HaasBuffer(count)
            for row in 0..<hidden {
                let out = mixed.pointer + row * frames
                (line.pointer + kernel / 2).update(from: y.pointer + row * frames, count: frames)
                HaasMath.correlate(line.pointer, taps + row * kernel, taps: kernel, out, frames)
                MiniVector.shift(out, shift[row], out, frames)
            }
            HaasMath.gelu(mixed.pointer, count)
            let added = try multiply(name + "time\(number).mix", mixed, rows: hidden, inner: hidden, columns: frames)
            MiniMath.add(added.pointer, into: y.pointer, count: count)
            withExtendedLifetime((line, added)) {}
        }
        let gathered = try attend(y, name, hidden: hidden, frames: frames)
        MiniMath.add(gathered.pointer, into: y.pointer, count: count)
        try normalize(y, name + "norm1", rows: hidden, columns: frames)
        let wide = try multiply(name + "feed1", y, rows: hidden, inner: hidden, columns: frames)
        HaasMath.quickGelu(wide.pointer, count)
        let fed = try multiply(name + "feed2", wide, rows: hidden, inner: hidden, columns: frames)
        MiniMath.add(fed.pointer, into: y.pointer, count: count)
        try normalize(y, name + "norm2", rows: hidden, columns: frames)
        let result = try multiply(name + "widen", y, rows: rows, inner: hidden, columns: frames)
        MiniMath.add(x.pointer, into: result.pointer, count: rows * frames)
        withExtendedLifetime((x, gathered, fed)) {}
        return result
    }

    /// ほかの時刻から、関係のある所を集める
    private func attend(_ x: HaasBuffer, _ name: String, hidden: Int, frames: Int) throws -> HaasBuffer {
        let head = hidden / FocusPrinter.heads, part = head * frames
        let query = try multiply(name + "query", x, rows: hidden, inner: hidden, columns: frames)
        let key = try multiply(name + "key", x, rows: hidden, inner: hidden, columns: frames)
        let value = try multiply(name + "value", x, rows: hidden, inner: hidden, columns: frames)
        let turned = HaasBuffer(part), scores = HaasBuffer(frames * frames), found = HaasBuffer(part), gathered = HaasBuffer(hidden * frames)
        for index in 0..<FocusPrinter.heads {
            HaasMath.transpose(query.pointer + index * part, rows: head, columns: frames, into: turned.pointer)
            HaasMath.multiply(turned.pointer, key.pointer + index * part, scores.pointer, rows: frames, inner: head, columns: frames)
            MiniVector.scale(scores.pointer, 1 / Float(head).squareRoot(), scores.pointer, frames * frames)
            HaasMath.softmax(scores.pointer, rows: frames, columns: frames)
            HaasMath.transpose(value.pointer + index * part, rows: head, columns: frames, into: turned.pointer)
            HaasMath.multiply(scores.pointer, turned.pointer, found.pointer, rows: frames, inner: frames, columns: head)
            HaasMath.transpose(found.pointer, rows: frames, columns: head, into: gathered.pointer + index * part)
        }
        withExtendedLifetime((query, key, value, turned, scores, found)) {}
        return try multiply(name + "gather", gathered, rows: hidden, inner: hidden, columns: frames)
    }

    // MARK: そろえる、並べ替える

    /// 列ごとに、平均 0、ばらつき 1 にそろえる
    private func normalize(_ x: HaasBuffer, _ name: String, rows: Int, columns: Int) throws {
        let scale = try weights.vector(name + ".scale", count: rows), shift = try weights.vector(name + ".shift", count: rows)
        let ones = HaasBuffer(rows), line = HaasBuffer(columns), squares = HaasBuffer(rows * columns)
        HaasMath.fill(ones.pointer, 1, stride: 1, rows)
        HaasMath.multiply(ones.pointer, x.pointer, line.pointer, rows: 1, inner: rows, columns: columns)
        MiniVector.scale(line.pointer, 1 / Float(rows), line.pointer, columns)
        for row in 0..<rows { HaasMath.subtract(x.pointer + row * columns, line.pointer, x.pointer + row * columns, columns) }
        HaasMath.square(x.pointer, squares.pointer, rows * columns)
        HaasMath.multiply(ones.pointer, squares.pointer, line.pointer, rows: 1, inner: rows, columns: columns)
        MiniVector.scaleShift(line.pointer, 1 / Float(rows), 1e-6, line.pointer, columns)
        HaasMath.inverseSquareRoot(line.pointer, columns)
        for row in 0..<rows {
            let out = x.pointer + row * columns
            MiniVector.multiply(out, line.pointer, out, columns)
            MiniVector.scaleShift(out, scale[row], shift[row], out, columns)
        }
        withExtendedLifetime((ones, line, squares)) {}
    }

    /// 行を 64 の組に分けて、組ごとに平均 0、ばらつき 1 にそろえる
    private func group(_ x: HaasBuffer, _ name: String, _ frames: Int) throws -> HaasBuffer {
        let count = bands * channels
        let scale = try weights.vector(name + ".scale", count: count), shift = try weights.vector(name + ".shift", count: count)
        HaasMath.parallel(channels) { number in
            let part = x.pointer + number * bands * frames, size = bands * frames
            MiniVector.shift(part, -MiniVector.mean(part, size), part, size)
            let spread = 1 / (MiniMath.sumOfSquares(part, count: size) / Float(size) + 1e-5).squareRoot()
            for band in 0..<bands {
                let row = number * bands + band, out = part + band * frames
                MiniVector.scaleShift(out, spread * scale[row], shift[row], out, frames)
            }
        }
        return x
    }

    /// それまでの段の結果を、行ごとに決まった割合で合わせる
    private func mix(_ outputs: [HaasBuffer], _ name: String, _ frames: Int) throws -> HaasBuffer {
        guard outputs.count > 1 else { return outputs[0] }
        let rows = bands * channels, shares = try weights.values(name, count: outputs.count * rows), result = HaasBuffer(rows * frames)
        HaasMath.parallel(channels) { number in
            for row in number * bands..<(number + 1) * bands {
                for (index, output) in outputs.enumerated() {
                    HaasMath.accumulate(
                        output.pointer + row * frames, stride: 1, shares.pointer[index * rows + row], into: result.pointer + row * frames, frames)
                }
            }
        }
        withExtendedLifetime((outputs, shares)) {}
        return result
    }

    /// [a][b][時刻] を [b][a][時刻] に並べ替える
    private func turn(_ x: HaasBuffer, _ a: Int, _ b: Int, _ frames: Int) -> HaasBuffer {
        let result = HaasBuffer(a * b * frames)
        for index in 0..<a {
            HaasMath.copy(
                x.pointer + index * b * frames, stride: frames, into: result.pointer + index * frames, stride: a * frames, rows: b, columns: frames)
        }
        withExtendedLifetime(x) {}
        return result
    }

    /// 間引いた時刻を、同じ値を並べて元の数に戻す
    private func stretch(_ x: HaasBuffer, by step: Int, _ count: Int) -> HaasBuffer {
        guard step > 1 else { return x }
        let result = HaasBuffer(count * step)
        for offset in 0..<step { HaasMath.copy(x.pointer, stride: 1, into: result.pointer + offset, stride: step, rows: count, columns: 1) }
        withExtendedLifetime(x) {}
        return result
    }

    // MARK: 1 つにまとめる

    /// 大事な時刻ほど重く見た、平均と散らばりから、192 個の数にする
    private func finish(_ x: HaasBuffer, rows: Int, _ frames: Int) throws -> [Float] {
        let narrow = FocusPrinter.narrow, line = HaasBuffer(frames)
        let mean = HaasBuffer(rows), spread = HaasBuffer(rows)
        for row in 0..<rows {
            let from = x.pointer + row * frames, middle = MiniVector.mean(from, frames)
            MiniVector.shift(from, -middle, line.pointer, frames)
            mean.pointer[row] = middle
            spread.pointer[row] = (MiniMath.sumOfSquares(line.pointer, count: frames) / Float(frames - 1) + 1e-7).squareRoot()
        }
        // 時刻によらない分は、先に 1 回だけ計算しておく
        let looks = try multiply("pool.values", x, rows: narrow, inner: rows, columns: frames, hasBias: false)
        let whole = try multiply("pool.mean", mean, rows: narrow, inner: rows, columns: 1, hasBias: false)
        let wide = try multiply("pool.spread", spread, rows: narrow, inner: rows, columns: 1, hasBias: false)
        let bias = try weights.vector("pool.bias", count: narrow)
        for row in 0..<narrow {
            let out = looks.pointer + row * frames
            MiniVector.shift(out, whole.pointer[row] + wide.pointer[row] + bias[row], out, frames)
        }
        MiniVector.tanh(looks.pointer, looks.pointer, narrow * frames)
        let shares = try multiply("pool.leave", looks, rows: rows, inner: narrow, columns: frames)
        HaasMath.softmax(shares.pointer, rows: rows, columns: frames)
        let summary = HaasBuffer(2 * rows)
        for row in 0..<rows {
            let from = x.pointer + row * frames
            MiniVector.multiply(shares.pointer + row * frames, from, line.pointer, frames)
            let middle = MiniVector.sum(line.pointer, frames)
            summary.pointer[row] = middle
            summary.pointer[rows + row] = max(MiniMath.dot(line.pointer, from, count: frames) - middle * middle, 1e-7).squareRoot()
        }
        let last = try multiply("dense", summary, rows: FocusPrinter.size, inner: 2 * rows, columns: 1)
        let print = VoiceGroups.unit(Array(UnsafeBufferPointer(start: last.pointer, count: FocusPrinter.size)))
        withExtendedLifetime((x, line, mean, spread, whole, wide, last)) {}
        return print
    }
}
