import Accelerate
import Foundation
import MinutesEngine

/// 離れた先生の声を、聞きやすくする。いつも鳴っている雑音を弱め、小さい声を大きくする。
/// 16kHz、モノラルの音を続けて渡すと、つなぎ目のない音にして返す（16 ミリ秒遅れる）。
public final class VoiceCleaner {
    public init() {}

    public static let rate = 16_000.0

    /// 一度に見る標本の数と、ずらす数。32 ミリ秒ずつを、半分ずつ重ねて見る。
    private static let size = 512, hop = 256
    private static let bins = size / 2 + 1
    /// 音の高さを、耳の細かさに合わせて分ける数
    private static let bands = 40
    /// 雑音だけの所を、どこまで小さくするか
    private static let least: Float = 0.12
    /// 声の大きさをそろえる目標（dB）と、いちばん大きくする倍率（dB）
    private static let target: Float = -24, most: Float = 30

    private let tables = VoiceCleaner.shared

    /// まだ処理していない音と、次の音に重ねる分。初めは前の音がないので 0 にしておく。
    private var waiting = [Float](repeating: 0, count: VoiceCleaner.hop)
    private var overlap = [Float](repeating: 0, count: VoiceCleaner.hop)

    /// 高さごとの、ならした強さ、いちばん静かだった時の強さ、前にどれくらい声があったか
    private var smooth: [Float] = [], quietest: [Float] = [], upcoming: [Float] = []
    private var trust = [Float](repeating: 1, count: VoiceCleaner.bands)
    private var count = 0
    /// 声の大きさ（dB）と、それを測った回数、いまの倍率（dB）
    private var loudness = VoiceCleaner.target, voices = 0, boost: Float = 0

    /// 計算に使う表。作るのに時間がかかるので、1 度だけ作る。
    private final class Tables: @unchecked Sendable {
        /// 窓を掛けて周波数に分ける行列と、元に戻して窓を掛ける行列。前半が cos、後半が sin。
        let analysis = HaasBuffer(size * 2 * bins), synthesis = HaasBuffer(2 * bins * size)
        /// 周波数を bands 個にまとめる行列と、その逆
        let gather = HaasBuffer(bins * bands), spread = HaasBuffer(bands * bins)
        /// 声が聞き取りやすくなるように、高さごとに強める割合
        let tone: [Float]

        init() {
            let wave = (0..<size).map { cos(2 * Double.pi * Double($0) / Double(size)) }
            for sample in 0..<size {
                let window = sin(Double.pi * (Double(sample) + 0.5) / Double(size))
                for bin in 0..<bins {
                    let turn = sample * bin % size, side = bin == 0 || bin == bins - 1 ? 1.0 : 2.0
                    let real = window * wave[turn], imaginary = -window * wave[(turn + size - size / 4) % size]
                    analysis.pointer[sample * 2 * bins + bin] = Float(real)
                    analysis.pointer[sample * 2 * bins + bins + bin] = Float(imaginary)
                    synthesis.pointer[bin * size + sample] = Float(real * side / Double(size))
                    synthesis.pointer[(bins + bin) * size + sample] = Float(imaginary * side / Double(size))
                }
            }
            func mel(_ hertz: Double) -> Double { 2595 * log10(1 + hertz / 700) }
            let last = mel(rate / 2)
            for bin in 0..<bins {
                let place = mel(Double(bin) * rate / Double(size)) / last * Double(bands - 1), low = min(Int(place), bands - 2)
                for (band, weight) in [(low, 1 - (place - Double(low))), (low + 1, place - Double(low))] {
                    gather.pointer[bin * bands + band] = Float(weight)
                    spread.pointer[band * bins + bin] = Float(weight)
                }
            }
            tone = (0..<bands).map { band -> Float in
                let hertz = 700 * (pow(10, last * Double(band) / Double(bands - 1) / 2595) - 1)
                if hertz < 250 { return hertz < 110 ? 0 : 0.7 }
                return (2000...5500).contains(hertz) ? 1.4 : 1
            }
        }
    }

    private static let shared = Tables()

    public func process(_ samples: [Float]) -> [Float] {
        waiting += samples
        let size = VoiceCleaner.size, hop = VoiceCleaner.hop, bins = VoiceCleaner.bins, bands = VoiceCleaner.bands
        let frames = (waiting.count - size) / hop + 1
        guard waiting.count >= size else { return [] }

        let pieces = HaasBuffer(frames * size), spectrum = HaasBuffer(frames * 2 * bins)
        let power = HaasBuffer(frames * 2 * bins), energies = HaasBuffer(frames * bands)
        waiting.withUnsafeBufferPointer { source in
            HaasMath.copy(source.baseAddress!, stride: hop, into: pieces.pointer, stride: size, rows: frames, columns: size)
        }
        HaasMath.multiply(pieces.pointer, tables.analysis.pointer, spectrum.pointer, rows: frames, inner: size, columns: 2 * bins)
        HaasMath.square(spectrum.pointer, power.pointer, frames * 2 * bins)
        for frame in 0..<frames {
            let line = power.pointer + frame * 2 * bins
            vDSP_vadd(line, 1, line + bins, 1, line, 1, vDSP_Length(bins))
            HaasMath.multiply(line, tables.gather.pointer, energies.pointer + frame * bands, rows: 1, inner: bins, columns: bands)
        }

        let gains = HaasBuffer(frames * bands), wide = HaasBuffer(frames * bins)
        for frame in 0..<frames { measure(energies.pointer + frame * bands, into: gains.pointer + frame * bands) }
        HaasMath.multiply(gains.pointer, tables.spread.pointer, wide.pointer, rows: frames, inner: bands, columns: bins)
        for frame in 0..<frames {
            let line = spectrum.pointer + frame * 2 * bins, gain = wide.pointer + frame * bins
            vDSP_vmul(line, 1, gain, 1, line, 1, vDSP_Length(bins))
            vDSP_vmul(line + bins, 1, gain, 1, line + bins, 1, vDSP_Length(bins))
        }
        HaasMath.multiply(spectrum.pointer, tables.synthesis.pointer, pieces.pointer, rows: frames, inner: 2 * bins, columns: size)

        var result = [Float](repeating: 0, count: frames * hop)
        for frame in 0..<frames {
            let piece = pieces.pointer + frame * size
            for index in 0..<hop {
                result[frame * hop + index] = overlap[index] + piece[index]
                overlap[index] = piece[hop + index]
            }
        }
        waiting.removeFirst(frames * hop)
        var low: Float = -0.98, high: Float = 0.98
        result.inPlace { vDSP_vclip($0, 1, &low, &high, $0, 1, vDSP_Length(frames * hop)) }
        return result
    }

    /// 高さごとの強さから、どれくらい残すかを決める
    private func measure(_ energies: UnsafeMutablePointer<Float>, into gains: UnsafeMutablePointer<Float>) {
        let bands = VoiceCleaner.bands
        if smooth.isEmpty {
            smooth = (0..<bands).map { energies[$0] }
            quietest = smooth
            upcoming = smooth
        }
        var voice: Float = 0, kept: Float = 0, heard: Float = 0
        for band in 0..<bands {
            let energy = energies[band] + 1e-9
            smooth[band] += (energy - smooth[band]) * 0.3
            quietest[band] = min(quietest[band], smooth[band])
            upcoming[band] = min(upcoming[band], smooth[band])
            // 1 秒ほどの間でいちばん静かだった時を、雑音の強さと考える
            let ratio = energy / (quietest[band] * 1.8 + 1e-9)
            let clear = 0.92 * trust[band] + 0.08 * max(ratio - 1, 0)
            let gain = max(clear / (1 + clear), VoiceCleaner.least)
            trust[band] = gain * gain * ratio
            gains[band] = gain * tables.tone[band]
            // 330Hz から 4.8kHz まで
            if band >= 6, band < 32 {
                voice += energy * gain * gain
                kept += gain
                heard += 1
            }
        }
        count += 1
        if count % 45 == 0 {
            quietest = upcoming
            upcoming = smooth
        }
        // 声がある時だけ、大きさを測り直す
        if kept / heard > 0.45 {
            let level = 10 * log10(voice * 4 / Float(VoiceCleaner.size * VoiceCleaner.size) + 1e-10)
            voices += 1
            loudness += (level - loudness) * max(level > loudness ? 0.2 : 0.01, 1 / Float(voices))
        }
        let goal = min(max(VoiceCleaner.target - loudness, 0), VoiceCleaner.most)
        boost += (goal - boost) * (goal < boost ? 0.3 : 0.03)
        let scale = pow(10, boost / 20)
        for band in 0..<bands { gains[band] *= scale }
    }
}
