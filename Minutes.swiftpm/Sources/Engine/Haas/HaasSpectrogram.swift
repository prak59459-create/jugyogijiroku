import Foundation

/// 音声（16kHz、モノラル）を、時刻ごとの音の高さの分布（対数メルスペクトログラム）に変える。
final class HaasSpectrogram: @unchecked Sendable {
    struct Result {
        /// frames × bins
        var values: HaasBuffer
        var frames: Int
    }

    private let config: HaasModel.Config
    /// 窓を掛けて周波数に分ける行列（窓の長さ × 周波数の数の 2 倍）。前半が cos、後半が sin。
    private let transform: HaasBuffer
    /// 周波数の強さを bins 個にまとめる行列（周波数の数の 2 倍 × bins）
    private let filters: HaasBuffer
    private var frequencies: Int { config.transformSize / 2 + 1 }

    init(model: HaasModel) throws {
        config = model.config
        let window = config.windowSize, count = config.transformSize / 2 + 1
        let shape = try model.values("preprocessor.featurizer.window", count: window)
        transform = HaasBuffer(window * 2 * count)
        let first = (config.transformSize - window) / 2
        for sample in 0..<window {
            let row = transform.pointer + sample * 2 * count
            let step = -2 * Double.pi * Double(sample + first) / Double(config.transformSize)
            for frequency in 0..<count {
                let angle = step * Double(frequency)
                row[frequency] = Float(cos(angle)) * shape.pointer[sample]
                row[count + frequency] = Float(sin(angle)) * shape.pointer[sample]
            }
        }
        let bank = try model.transposed("preprocessor.featurizer.fb", rows: config.bins, columns: count)
        filters = HaasBuffer(2 * count * config.bins)
        for half in 0..<2 { (filters.pointer + half * count * config.bins).update(from: bank.pointer, count: count * config.bins) }
    }

    /// 短すぎて何も聞き取れない時は nil
    func callAsFunction(_ samples: ArraySlice<Float>) -> Result? {
        let window = config.windowSize, hop = config.hop, bins = config.bins, count = samples.count
        let frames = count / hop
        guard frames >= 2 else { return nil }
        // 高い音を強める。前後には、窓がはみ出す分の 0 を置く。
        let signal = HaasBuffer(count + 2 * window)
        let start = signal.pointer + window / 2
        samples.withUnsafeBufferPointer { samples in
            let source = samples.baseAddress!
            start[0] = source[0]
            MiniVector.scaleAdd(source, -config.preemphasis, source + 1, start + 1, count - 1)
        }

        let result = HaasBuffer(frames * bins)
        let group = min(512, frames)
        let pieces = HaasBuffer(group * window), spectrum = HaasBuffer(group * 2 * frequencies)
        var frame = 0
        while frame < frames {
            let length = min(group, frames - frame)
            HaasMath.copy(signal.pointer + frame * hop, stride: hop, into: pieces.pointer, stride: window, rows: length, columns: window)
            HaasMath.multiply(pieces.pointer, transform.pointer, spectrum.pointer, rows: length, inner: window, columns: 2 * frequencies)
            HaasMath.square(spectrum.pointer, spectrum.pointer, length * 2 * frequencies)
            HaasMath.multiply(spectrum.pointer, filters.pointer, result.pointer + frame * bins, rows: length, inner: 2 * frequencies, columns: bins)
            frame += length
        }
        MiniVector.shift(result.pointer, config.logGuard, result.pointer, frames * bins)
        HaasMath.logarithm(result.pointer, frames * bins)

        // 音の高さごとに、平均 0、ばらつき 1 にそろえる。録音の音量の違いはここで消える。
        let turned = HaasBuffer(frames * bins)
        HaasMath.transpose(result.pointer, rows: frames, columns: bins, into: turned.pointer)
        for bin in 0..<bins {
            let line = turned.pointer + bin * frames
            MiniVector.shift(line, -MiniVector.mean(line, frames), line, frames)
            let deviation = (MiniMath.sumOfSquares(line, count: frames) / Float(frames - 1)).squareRoot()
            MiniVector.scale(line, 1 / (deviation + config.spectrogramEpsilon), line, frames)
        }
        HaasMath.transpose(turned.pointer, rows: bins, columns: frames, into: result.pointer)
        return Result(values: result, frames: frames)
    }
}
