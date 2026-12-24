import Foundation

/// エンコーダーの入り口。スペクトログラムを畳み込みで 1/8 の長さに縮め、エンコーダーの幅の列に変える。
/// 途中の値は [時間][音の高さ][チャンネル] の順に並べる。
final class HaasSubsampling: @unchecked Sendable {
    /// 3×3 の窓を 2 つおきに当てる段
    private struct Stage {
        /// この段の後の音の高さの数
        var bins: Int
        /// 最初の段: 窓の 9 か所と定数を、チャンネルごとの値に変える行列（10 × channels）
        var spread: HaasBuffer?
        /// 2 段目から: 窓の 9 か所の重みと定数（どちらも、音の高さの数だけ同じ値を並べたもの）
        var taps: HaasBuffer?
        var tapBias: HaasBuffer?
        /// チャンネルどうしを混ぜる行列（channels × channels。転置したもの）と定数
        var mix: HaasBuffer?
        var mixBias: HaasBuffer?
    }

    private let config: HaasModel.Config
    private let channels: Int
    private var stages: [Stage] = []
    private let output: HaasBuffer
    private let bias: HaasBuffer

    init(model: HaasModel) throws {
        config = model.config
        let prefix = "encoder.pre_encode."
        guard let first = model.file.tensor(prefix + "conv.0.weight") else { throw GGUFError.missingTensor(prefix + "conv.0.weight") }
        let channels = first.elementCount / 9
        self.channels = channels
        let flat = channels * (config.bins >> config.stages)
        output = try model.values(prefix + "out.weight", count: config.width * flat)
        bias = try model.values(prefix + "out.bias", count: config.width)

        /// 音の高さの数だけ、同じ列を並べる
        func tile(_ source: UnsafePointer<Float>, _ bins: Int, into out: UnsafeMutablePointer<Float>) {
            for bin in 0..<bins { (out + bin * channels).update(from: source, count: channels) }
        }
        for index in 0..<config.stages {
            let bins = config.bins >> (index + 1)
            let name = prefix + "conv.\(index == 0 ? 0 : 3 * index - 1)"
            // 9 × channels に、定数の行を足す
            let weight = HaasBuffer(10 * channels)
            let turned = try model.transposed(name + ".weight", rows: channels, columns: 9)
            weight.pointer.update(from: turned.pointer, count: 9 * channels)
            let constant = try model.values(name + ".bias", count: channels)
            guard index > 0 else {
                (weight.pointer + 9 * channels).update(from: constant.pointer, count: channels)
                stages.append(Stage(bins: bins, spread: weight))
                continue
            }
            let taps = HaasBuffer(9 * bins * channels), tapBias = HaasBuffer(bins * channels), mixBias = HaasBuffer(bins * channels)
            for tap in 0..<9 { tile(weight.pointer + tap * channels, bins, into: taps.pointer + tap * bins * channels) }
            tile(constant.pointer, bins, into: tapBias.pointer)
            let point = prefix + "conv.\(3 * index)"
            let mix = try model.transposed(point + ".weight", rows: channels, columns: channels)
            let mixConstant = try model.values(point + ".bias", count: channels)
            tile(mixConstant.pointer, bins, into: mixBias.pointer)
            stages.append(Stage(bins: bins, taps: taps, tapBias: tapBias, mix: mix, mixBias: mixBias))
        }
    }

    /// width × frames の列にして返す
    func callAsFunction(_ spectrogram: HaasSpectrogram.Result) -> (values: HaasBuffer, frames: Int) {
        let last = config.stages, bins = config.bins >> last, width = config.width
        let frames = config.reduced(spectrogram.frames, stage: last)
        let flat = HaasBuffer(frames * channels * bins)
        // 途中の値が大きいので、少しずつ進める
        var frame = 0
        while frame < frames {
            let range = frame..<min(frame + 16, frames)
            let part = rows(range, stage: last, of: spectrogram)
            for row in 0..<range.count {
                HaasMath.transpose(
                    part.pointer + row * bins * channels, rows: bins, columns: channels, into: flat.pointer + (frame + row) * bins * channels)
            }
            frame = range.upperBound
        }
        let turned = HaasBuffer(frames * channels * bins), values = HaasBuffer(width * frames)
        HaasMath.transpose(flat.pointer, rows: frames, columns: channels * bins, into: turned.pointer)
        HaasMath.multiply(output.pointer, turned.pointer, values.pointer, rows: width, inner: channels * bins, columns: frames)
        let scale = Float(width).squareRoot()
        for channel in 0..<width {
            let line = values.pointer + channel * frames
            MiniVector.scaleShift(line, scale, scale * bias.pointer[channel], line, frames)
        }
        return (values, frames)
    }

    /// stage 段目の後の、range の時刻の値
    private func rows(_ range: Range<Int>, stage number: Int, of spectrogram: HaasSpectrogram.Result) -> HaasBuffer {
        let stage = stages[number - 1], isFirst = number == 1
        let before = config.bins >> (number - 1), depth = isFirst ? 1 : channels
        // 窓は 1 つ前から 1 つ後までを見る。範囲の外は 0 とみなすので、周りに 0 を残した場所に写す。
        let needed = (2 * range.lowerBound - 1)..<(2 * range.upperBound)
        let valid = needed.clamped(to: 0..<config.reduced(spectrogram.frames, stage: number - 1))
        let stride = (before + 2) * depth
        let padded = HaasBuffer(needed.count * stride)
        let target = padded.pointer + (valid.lowerBound - needed.lowerBound) * stride + depth
        if isFirst {
            HaasMath.copy(
                spectrogram.values.pointer + valid.lowerBound * before, stride: before, into: target, stride: stride,
                rows: valid.count, columns: before)
        } else {
            let values = rows(valid, stage: number - 1, of: spectrogram)
            HaasMath.copy(values.pointer, stride: before * depth, into: target, stride: stride, rows: valid.count, columns: before * depth)
        }

        let bins = stage.bins, line = bins * channels
        let result = HaasBuffer(range.count * line)
        if let spread = stage.spread {
            let windows = HaasBuffer(range.count * bins * 10)
            for row in 0..<range.count {
                let out = windows.pointer + row * bins * 10
                for tap in 0..<9 {
                    // 2 つおきの値を縦に写す
                    HaasMath.copy(padded.pointer + (2 * row + tap / 3) * stride + tap % 3, stride: 2, into: out + tap, stride: 10, rows: bins, columns: 1)
                }
                for bin in 0..<bins { out[bin * 10 + 9] = 1 }
            }
            HaasMath.multiply(windows.pointer, spread.pointer, result.pointer, rows: range.count * bins, inner: 10, columns: channels)
        } else if let taps = stage.taps, let tapBias = stage.tapBias, let mix = stage.mix, let mixBias = stage.mixBias {
            let filtered = HaasBuffer(range.count * line), picked = HaasBuffer(line)
            for row in 0..<range.count {
                let out = filtered.pointer + row * line
                out.update(from: tapBias.pointer, count: line)
                for tap in 0..<9 {
                    HaasMath.copy(
                        padded.pointer + (2 * row + tap / 3) * stride + tap % 3 * channels, stride: 2 * channels,
                        into: picked.pointer, stride: channels, rows: bins, columns: channels)
                    MiniVector.multiplyAdd(picked.pointer, taps.pointer + tap * line, out, out, line)
                }
            }
            HaasMath.multiply(filtered.pointer, mix.pointer, result.pointer, rows: range.count * bins, inner: channels, columns: channels)
            for row in 0..<range.count { MiniMath.add(mixBias.pointer, into: result.pointer + row * line, count: line) }
        }
        HaasMath.rectify(result.pointer, range.count * line)
        return result
    }
}
