import Foundation

/// 音声（16kHz、モノラル）を、時刻ごとの音の高さの分布（対数メルスペクトログラム）に変える。
public final class HaasSpectrogram: @unchecked Sendable {
    public struct Result {
        /// frames × bins
        public var values: HaasBuffer
        public var frames: Int

        public init(values: HaasBuffer, frames: Int) {
            self.values = values
            self.frames = frames
        }
    }

    private let config: HaasModel.Config
    /// 窓を掛けて周波数に分ける行列（窓の長さ × 周波数の数の 2 倍）。前半が cos、後半が sin。
    private let transform: HaasBuffer
    /// 周波数の強さを bins 個にまとめる行列（周波数の数の 2 倍 × bins）
    private let filters: HaasBuffer
    private var frequencies: Int { config.transformSize / 2 + 1 }
    /// 声の強さの何倍までを聞き取るか。ふつうの大きさで録れた声では、公式のプログラムが足す数と同じになる。
    private static let softest: Float = 3e-7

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

    /// 短すぎて何も聞き取れない時は nil。
    /// cleans なら、録音の音量をそろえて、部屋の響きを弱める。false なら、公式のプログラムと同じ計算をする。
    func callAsFunction(_ samples: ArraySlice<Float>, cleans: Bool) -> Result? {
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
        let pieces = HaasBuffer(group * window), spectrum = HaasBuffer(frames * 2 * frequencies)
        for frame in stride(from: 0, to: frames, by: group) {
            let length = min(group, frames - frame)
            HaasMath.copy(signal.pointer + frame * hop, stride: hop, into: pieces.pointer, stride: window, rows: length, columns: window)
            HaasMath.multiply(
                pieces.pointer, transform.pointer, spectrum.pointer + frame * 2 * frequencies, rows: length, inner: window, columns: 2 * frequencies)
        }
        if cleans { HaasEcho.weaken(spectrum.pointer, frames: frames, frequencies: frequencies) }
        HaasMath.square(spectrum.pointer, spectrum.pointer, frames * 2 * frequencies)
        HaasMath.multiply(spectrum.pointer, filters.pointer, result.pointer, rows: frames, inner: 2 * frequencies, columns: bins)
        // いつも同じ数を足すと、小さく録れた声の弱い音が隠れてしまうので、録音の音量に合わせる
        let strength: Float = cleans ? loudness(result, frames) : 0
        let added = strength > 0 ? strength * HaasSpectrogram.softest : config.logGuard
        MiniVector.shift(result.pointer, added, result.pointer, frames * bins)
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

    /// 声の強さ。コマごとの強さの、上から 1/5 の所。
    /// 声がない所の音を消してある録音では、そこが 0 になるので、いちばん強い所の 1/40（ふつうの声では、これより小さくならない）までにする。
    private func loudness(_ energies: HaasBuffer, _ frames: Int) -> Float {
        let ones = HaasBuffer(config.bins), sums = HaasBuffer(frames)
        HaasMath.fill(ones.pointer, 1, stride: 1, config.bins)
        HaasMath.multiply(energies.pointer, ones.pointer, sums.pointer, rows: frames, inner: config.bins, columns: 1)
        HaasMath.sort(sums.pointer, frames)
        return max(sums.pointer[(frames - 1) * 4 / 5], sums.pointer[frames - 1] / 40)
    }
}
