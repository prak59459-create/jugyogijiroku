import Foundation

/// 声から、声の主を表す 192 個の数（声紋）を作るモデル CAM++（Alibaba の 3D-Speaker）。
/// 同じ人の声どうしは向きが近くなるので、1 つの授業の中で、話している人を分けるのに使う。
/// Swift Playground は最適化なしでビルドするので、Accelerate を呼ぶ回数が少なくなるように、時刻 × 周波数 × チャンネルの順に並べて計算する。
public final class VoicePrinter: @unchecked Sendable {
    public static let size = 192
    public static let sampleRate = 16_000
    /// 見る長さ（秒）。長く聞いても、見分ける正しさは変わらない。
    public static let longest = 3.0
    /// これより短い声は、誰の声か分からない
    public static let shortest = 0.45

    /// 掛け算 1 つ分の重み（入力 × 出力）。定数を足す時は、入力の最後に置く 1 と掛ける行を足してある。
    private struct Layer {
        var weight: HaasBuffer
        var outputs: Int
        var hasBias: Bool
        /// 掛ける入力の 1 行の長さ
        var width: Int
    }

    /// 平均とばらつきをそろえる重み
    private struct Norm {
        var scale: HaasBuffer
        var shift: HaasBuffer
        var count: Int
    }

    /// 2 回畳み込んで、元の値に足す所
    private struct Residual {
        var first: Layer
        var second: Layer
        var shortcut: Layer?
        /// 周波数を間引く間隔
        var step: Int
    }

    /// 前の結果に 32 個の値を足していく所。まわりの様子から作る割合（mask）を掛ける。
    private struct Growth {
        var norm: Norm
        var narrow: Layer
        var local: Layer
        var mask1: Layer
        var mask2: Layer
    }

    private struct Block {
        var inputs: Int
        var layers: [Growth]
        var dilation: Int
        var norm: Norm
        var join: Layer
    }

    /// 時刻 × 周波数 × チャンネルの値。畳み込みがはみ出してもよいように、まわりに 1 つずつ 0 を置く。
    private final class Plane {
        let buffer: HaasBuffer
        let frames: Int
        let bands: Int
        let channels: Int
        /// 次の時刻までの数
        var stride: Int { (bands + 2) * channels }
        var count: Int { (frames + 2) * stride }
        /// 0 でない所の始まり
        var first: UnsafeMutablePointer<Float> { buffer.pointer + stride + channels }

        init(frames: Int, bands: Int, channels: Int) {
            self.frames = frames
            self.bands = bands
            self.channels = channels
            buffer = HaasBuffer((frames + 2) * (bands + 2) * channels)
        }
    }

    private static let window = 400, hop = 160, frequencies = 256, bins = 80, channels = 32
    private static let growth = 32, narrow = 128, half = 64, segment = 100

    private let transform: HaasBuffer
    private let filters: HaasBuffer
    /// 列ごとの合計を求める時に掛ける 1
    private let ones: HaasBuffer
    private let entrance: Layer
    private let residuals: [Residual]
    private let exit: Layer
    private let tdnn: Layer
    private let blocks: [Block]
    private let dense: Layer
    private let denseNorm: Norm
    /// 教室の声の平均。引いておくと、部屋の響きの似かたに引きずられない。
    private let center: HaasBuffer

    public init(url: URL) throws {
        let file = try GGUFFile.open(url)
        guard file.architecture == "campplus" else { throw GGUFError.unsupportedArchitecture(file.architecture) }
        let weights = try HaasWeights(url: url, file: file)
        /// padded の時は、足す定数がないモデルでも、入力の最後に 1 が付いているものとして扱う
        func layer(_ name: String, _ inputs: Int, _ outputs: Int, padded: Bool = false) throws -> Layer {
            let turned = try weights.transposed(name + ".weight", rows: outputs, columns: inputs)
            let hasBias = file.tensor(name + ".bias") != nil
            guard hasBias || padded else { return Layer(weight: turned, outputs: outputs, hasBias: false, width: inputs) }
            let all = HaasBuffer((inputs + 1) * outputs)
            withExtendedLifetime(turned) { all.pointer.update(from: turned.pointer, count: inputs * outputs) }
            if hasBias { try weights.read(name + ".bias", count: outputs, into: all.pointer + inputs * outputs) }
            return Layer(weight: all, outputs: outputs, hasBias: true, width: inputs + 1)
        }
        func norm(_ name: String, _ count: Int) throws -> Norm {
            Norm(scale: try weights.values(name + ".scale", count: count), shift: try weights.values(name + ".shift", count: count), count: count)
        }
        let channels = VoicePrinter.channels, square = 9 * channels
        func residual(_ name: String, step: Int) throws -> Residual {
            Residual(
                first: try layer(name + ".conv1", square, channels), second: try layer(name + ".conv2", square, channels),
                shortcut: step > 1 ? try layer(name + ".shortcut", channels, channels) : nil, step: step)
        }

        entrance = try layer("head.conv1", 9, channels)
        residuals = [
            try residual("head.layer1.0", step: 2), try residual("head.layer1.1", step: 1),
            try residual("head.layer2.0", step: 2), try residual("head.layer2.1", step: 1),
        ]
        exit = try layer("head.conv2", square, channels)
        tdnn = try layer("tdnn", 5 * VoicePrinter.bins / 8 * channels, VoicePrinter.narrow)
        let counts = file.metadata["campplus.layers"]?.intArray ?? [], dilations = file.metadata["campplus.dilations"]?.intArray ?? []
        guard counts.count == 3, dilations.count == 3 else { throw GGUFError.missingMetadata("campplus.layers") }
        var width = VoicePrinter.narrow, blocks: [Block] = []
        for (index, count) in counts.enumerated() {
            let inputs = width, name = "block\(index + 1)"
            var layers: [Growth] = []
            for number in 1...count {
                let part = "\(name).\(number)"
                layers.append(Growth(
                    norm: try norm(part + ".norm", width), narrow: try layer(part + ".narrow", width, VoicePrinter.narrow),
                    local: try layer(part + ".local", 3 * VoicePrinter.narrow, VoicePrinter.growth),
                    mask1: try layer(part + ".mask1", VoicePrinter.narrow, VoicePrinter.half),
                    mask2: try layer(part + ".mask2", VoicePrinter.half, VoicePrinter.growth)))
                width += VoicePrinter.growth
            }
            blocks.append(Block(
                inputs: inputs, layers: layers, dilation: dilations[index], norm: try norm("transit\(index + 1).norm", width),
                join: try layer("transit\(index + 1)", width, width / 2, padded: true)))
            width /= 2
        }
        self.blocks = blocks
        dense = try layer("dense", width * 2, VoicePrinter.size)
        denseNorm = try norm("dense.norm", VoicePrinter.size)
        center = try weights.values("center", count: VoicePrinter.size)
        transform = VoicePrinter.makeTransform()
        filters = VoicePrinter.makeFilters()
        let frames = Int(VoicePrinter.longest * Double(VoicePrinter.sampleRate)) / VoicePrinter.hop
        ones = HaasBuffer(frames)
        HaasMath.fill(ones.pointer, 1, stride: 1, frames)
    }

    // MARK: 声紋を作る

    /// 16kHz、モノラルの声から作る、長さが 1 の 192 個の数。短すぎる時は nil。
    public func callAsFunction(_ samples: ArraySlice<Float>) -> [Float]? {
        let rate = Double(VoicePrinter.sampleRate)
        guard Double(samples.count) >= VoicePrinter.shortest * rate else { return nil }
        let heard = samples.prefix(Int(VoicePrinter.longest * rate))
        let sound = spectrogram(heard)
        var plane = convolve(sound, entrance, kernel: 3, step: 1)
        HaasMath.rectify(plane.buffer.pointer, plane.count)
        for residual in residuals {
            let first = convolve(plane, residual.first, kernel: 3, step: residual.step)
            HaasMath.rectify(first.buffer.pointer, first.count)
            let second = convolve(first, residual.second, kernel: 3, step: 1)
            let base = residual.shortcut.map { convolve(plane, $0, kernel: 1, step: residual.step) } ?? plane
            withExtendedLifetime(base) { MiniVector.add(second.buffer.pointer, base.buffer.pointer, second.buffer.pointer, second.count) }
            HaasMath.rectify(second.buffer.pointer, second.count)
            plane = second
        }
        plane = convolve(plane, exit, kernel: 3, step: 2)
        HaasMath.rectify(plane.buffer.pointer, plane.count)

        let frames = (plane.frames - 1) / 2 + 1
        var values = flatten(plane, frames: frames), width = VoicePrinter.narrow
        for block in blocks {
            values = run(block, values, frames: frames)
            width = block.join.outputs
        }
        return finish(values, frames: frames, width: width)
    }

    /// 25 ミリ秒ごとの、80 の高さの音の強さ（対数）。高さごとの平均は 0 にする。
    private func spectrogram(_ samples: ArraySlice<Float>) -> Plane {
        let window = VoicePrinter.window, hop = VoicePrinter.hop, bins = VoicePrinter.bins, spread = 2 * VoicePrinter.frequencies
        let frames = min((samples.count - window) / hop + 1, Int(VoicePrinter.longest * Double(VoicePrinter.sampleRate)) / hop)
        let pieces = HaasBuffer(frames * window), spectrum = HaasBuffer(frames * spread), result = HaasBuffer(frames * bins)
        samples.withUnsafeBufferPointer { samples in
            HaasMath.copy(samples.baseAddress!, stride: hop, into: pieces.pointer, stride: window, rows: frames, columns: window)
        }
        HaasMath.multiply(pieces.pointer, transform.pointer, spectrum.pointer, rows: frames, inner: window, columns: spread)
        HaasMath.square(spectrum.pointer, spectrum.pointer, frames * spread)
        HaasMath.multiply(spectrum.pointer, filters.pointer, result.pointer, rows: frames, inner: spread, columns: bins)
        HaasMath.raise(result.pointer, to: Float.ulpOfOne, frames * bins)
        HaasMath.logarithm(result.pointer, frames * bins)
        let mean = HaasBuffer(bins)
        average(result.pointer, rows: frames, columns: bins, into: mean.pointer)
        let plane = Plane(frames: frames, bands: bins, channels: 1)
        for frame in 0..<frames { HaasMath.subtract(result.pointer + frame * bins, mean.pointer, plane.first + frame * plane.stride, bins) }
        withExtendedLifetime((pieces, spectrum, result, mean)) {}
        return plane
    }

    /// 縦と横が kernel 個の畳み込み。周波数の向きは、step ごとに間引く。
    private func convolve(_ x: Plane, _ layer: Layer, kernel: Int, step: Int) -> Plane {
        let result = Plane(frames: x.frames, bands: (x.bands - 1) / step + 1, channels: layer.outputs)
        let group = min(64, x.frames), bands = result.bands, width = layer.width
        let inputs = HaasBuffer(group * bands * width), outputs = HaasBuffer(group * bands * layer.outputs)
        if layer.hasBias { HaasMath.fill(inputs.pointer + width - 1, 1, stride: width, group * bands) }
        let part = kernel * x.channels, margin = kernel / 2, line = bands * layer.outputs
        var frame = 0
        while frame < x.frames {
            let count = min(group, x.frames - frame)
            for offset in 0..<kernel {
                for index in 0..<count {
                    let source = x.first + (frame + index + offset - margin) * x.stride - margin * x.channels
                    let target = inputs.pointer + index * bands * width + offset * part
                    HaasMath.copy(source, stride: step * x.channels, into: target, stride: width, rows: bands, columns: part)
                }
            }
            HaasMath.multiply(inputs.pointer, layer.weight.pointer, outputs.pointer, rows: count * bands, inner: width, columns: layer.outputs)
            HaasMath.copy(outputs.pointer, stride: line, into: result.first + frame * result.stride, stride: result.stride, rows: count, columns: line)
            frame += count
        }
        withExtendedLifetime((x, inputs, outputs)) {}
        return result
    }

    /// 周波数とチャンネルを 1 列にまとめ、5 つの時刻ずつ見て、時刻を半分にする
    private func flatten(_ plane: Plane, frames: Int) -> HaasBuffer {
        let columns = plane.bands * plane.channels, width = tdnn.width
        let line = HaasBuffer((plane.frames + 5) * columns), inputs = HaasBuffer(frames * width), result = HaasBuffer(frames * tdnn.outputs)
        HaasMath.copy(plane.first, stride: plane.stride, into: line.pointer + 2 * columns, stride: columns, rows: plane.frames, columns: columns)
        for offset in 0..<5 {
            HaasMath.copy(
                line.pointer + offset * columns, stride: 2 * columns, into: inputs.pointer + offset * columns, stride: width, rows: frames, columns: columns)
        }
        HaasMath.fill(inputs.pointer + width - 1, 1, stride: width, frames)
        HaasMath.multiply(inputs.pointer, tdnn.weight.pointer, result.pointer, rows: frames, inner: width, columns: tdnn.outputs)
        HaasMath.rectify(result.pointer, frames * tdnn.outputs)
        withExtendedLifetime((plane, line, inputs)) {}
        return result
    }

    private func run(_ block: Block, _ x: HaasBuffer, frames: Int) -> HaasBuffer {
        let growth = VoicePrinter.growth, narrow = VoicePrinter.narrow, half = VoicePrinter.half
        let capacity = block.inputs + block.layers.count * growth, gap = block.dilation
        let all = HaasBuffer(frames * capacity), entered = HaasBuffer(frames * (capacity + 1))
        // 前後の時刻を見るので、両端に 0 を置く
        let slim = HaasBuffer((frames + 2 * gap) * narrow), taps = HaasBuffer(frames * 3 * narrow), grown = HaasBuffer(frames * growth)
        let whole = HaasBuffer(narrow), around = HaasBuffer(narrow + 1), middle = HaasBuffer(half + 1), wave = HaasBuffer(growth)
        let gates = HaasBuffer(growth), temporary = HaasBuffer(growth), inside = slim.pointer + gap * narrow
        HaasMath.copy(x.pointer, stride: block.inputs, into: all.pointer, stride: capacity, rows: frames, columns: block.inputs)

        /// 平均とばらつきをそろえ、負の値を 0 にして、最後に 1 を置く
        func enter(_ norm: Norm) {
            for frame in 0..<frames {
                let out = entered.pointer + frame * (norm.count + 1)
                MiniVector.multiplyAdd(all.pointer + frame * capacity, norm.scale.pointer, norm.shift.pointer, out, norm.count)
                out[norm.count] = 1
            }
            HaasMath.rectify(entered.pointer, frames * (norm.count + 1))
        }

        var width = block.inputs
        for layer in block.layers {
            enter(layer.norm)
            HaasMath.multiply(entered.pointer, layer.narrow.weight.pointer, inside, rows: frames, inner: width + 1, columns: narrow)
            HaasMath.rectify(inside, frames * narrow)
            for offset in 0..<3 {
                HaasMath.copy(
                    slim.pointer + offset * gap * narrow, stride: narrow, into: taps.pointer + offset * narrow, stride: 3 * narrow, rows: frames, columns: narrow)
            }
            HaasMath.multiply(taps.pointer, layer.local.weight.pointer, grown.pointer, rows: frames, inner: 3 * narrow, columns: growth)

            // 全体の平均と、2 秒ごとの平均から、32 個の割合を決めて掛ける
            average(inside, rows: frames, columns: narrow, into: whole.pointer)
            var start = 0
            while start < frames {
                let count = min(VoicePrinter.segment, frames - start)
                average(inside + start * narrow, rows: count, columns: narrow, into: around.pointer)
                MiniVector.add(around.pointer, whole.pointer, around.pointer, narrow)
                around.pointer[narrow] = 1
                HaasMath.multiply(around.pointer, layer.mask1.weight.pointer, middle.pointer, rows: 1, inner: narrow + 1, columns: half)
                HaasMath.rectify(middle.pointer, half)
                middle.pointer[half] = 1
                HaasMath.multiply(middle.pointer, layer.mask2.weight.pointer, wave.pointer, rows: 1, inner: half + 1, columns: growth)
                HaasMath.fill(gates.pointer, 1, stride: 1, growth)
                HaasMath.gate(gates.pointer, by: wave.pointer, growth, temporary: temporary.pointer)
                for frame in start..<start + count {
                    let row = grown.pointer + frame * growth
                    MiniVector.multiply(row, gates.pointer, row, growth)
                }
                start += count
            }
            HaasMath.copy(grown.pointer, stride: growth, into: all.pointer + width, stride: capacity, rows: frames, columns: growth)
            width += growth
        }
        enter(block.norm)
        let result = HaasBuffer(frames * block.join.outputs)
        HaasMath.multiply(entered.pointer, block.join.weight.pointer, result.pointer, rows: frames, inner: width + 1, columns: block.join.outputs)
        withExtendedLifetime((x, all, entered, slim, taps, grown)) {}
        withExtendedLifetime((whole, around, middle, wave, gates, temporary)) {}
        return result
    }

    /// 時刻の向きの平均と散らばりから、192 個の数にする
    private func finish(_ x: HaasBuffer, frames: Int, width: Int) -> [Float] {
        HaasMath.rectify(x.pointer, frames * width)
        let summary = HaasBuffer(width * 2), mean = summary.pointer, spread = summary.pointer + width
        average(x.pointer, rows: frames, columns: width, into: mean)
        for frame in 0..<frames { HaasMath.subtract(x.pointer + frame * width, mean, x.pointer + frame * width, width) }
        HaasMath.square(x.pointer, x.pointer, frames * width)
        average(x.pointer, rows: frames, columns: width, into: spread)
        MiniVector.scale(spread, Float(frames) / Float(max(frames - 1, 1)), spread, width)
        MiniVector.sqrt(spread, spread, width)
        var result = [Float](repeating: 0, count: VoicePrinter.size)
        result.withUnsafeMutableBufferPointer { buffer in
            let out = buffer.baseAddress!, count = VoicePrinter.size
            HaasMath.multiply(summary.pointer, dense.weight.pointer, out, rows: 1, inner: width * 2, columns: count)
            MiniVector.multiplyAdd(out, denseNorm.scale.pointer, denseNorm.shift.pointer, out, count)
            VoicePrinter.normalize(out)
            HaasMath.subtract(out, center.pointer, out, count)
            VoicePrinter.normalize(out)
        }
        withExtendedLifetime((x, summary)) {}
        return result
    }

    /// 長さを 1 にする
    static func normalize(_ x: UnsafeMutablePointer<Float>) {
        let length = MiniMath.sumOfSquares(x, count: size).squareRoot()
        MiniVector.scale(x, 1 / max(length, 1e-9), x, size)
    }

    /// 列ごとの平均
    private func average(_ x: UnsafePointer<Float>, rows: Int, columns: Int, into out: UnsafeMutablePointer<Float>) {
        HaasMath.multiply(ones.pointer, x, out, rows: 1, inner: rows, columns: columns)
        MiniVector.scale(out, 1 / Float(rows), out, columns)
    }

    // MARK: 音を高さに分ける行列

    /// 25 ミリ秒の音を、周波数ごとの cos と sin の成分に変える行列。
    /// 平均を引く、高い音を強める、窓を掛ける、という前の計算も、掛ける側に移してまとめてある（Kaldi と同じ計算）。
    private static func makeTransform() -> HaasBuffer {
        let size = 512, spread = 2 * frequencies
        let circle: [(cos: Double, sin: Double)] = (0..<size).map { step in
            let angle = -2 * Double.pi * Double(step) / Double(size)
            return (cos(angle), sin(angle))
        }
        let shape: [Double] = (0..<window).map { pow(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(window - 1)), 0.85) }
        let buffer = HaasBuffer(window * spread)
        for frequency in 0..<frequencies {
            var real = shape, imaginary = shape
            for sample in 0..<window {
                let point = circle[(sample * frequency) % size]
                real[sample] *= point.cos
                imaginary[sample] *= point.sin
            }
            write(real, into: buffer.pointer + frequency, stride: spread)
            write(imaginary, into: buffer.pointer + frequencies + frequency, stride: spread)
        }
        return buffer
    }

    /// 1 つ前の標本の 0.97 倍を引くことと、平均を引くことを、波の側に移して書く
    private static func write(_ wave: [Double], into out: UnsafeMutablePointer<Float>, stride: Int) {
        var moved = wave
        moved[0] = 0.03 * wave[0]
        for sample in 0..<window - 1 { moved[sample] -= 0.97 * wave[sample + 1] }
        let mean = moved.reduce(0, +) / Double(window)
        for sample in 0..<window { out[sample * stride] = Float(moved[sample] - mean) }
    }

    /// 周波数の強さを、メル尺度の 80 個にまとめる行列。cos と sin の両方の分がある。
    private static func makeFilters() -> HaasBuffer {
        func mel(_ frequency: Double) -> Double { 1127 * log(1 + frequency / 700) }
        let low = mel(20), step = (mel(Double(sampleRate) / 2) - low) / Double(bins + 1)
        let buffer = HaasBuffer(2 * frequencies * bins)
        for frequency in 0..<frequencies {
            let place = mel(Double(frequency * sampleRate) / 512)
            for bin in 0..<bins {
                let left = low + Double(bin) * step
                let weight = Float(max(0, min((place - left) / step, (left + 2 * step - place) / step)))
                buffer.pointer[frequency * bins + bin] = weight
                buffer.pointer[(frequencies + frequency) * bins + bin] = weight
            }
        }
        return buffer
    }
}
