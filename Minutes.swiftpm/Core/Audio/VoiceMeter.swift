import Accelerate
import AVFoundation
import MinutesEngine

/// 音の大きさ。いちばん大きい音を 0 とした dB で表す。
public enum SoundLevel {
    /// 何も入っていない時の値
    static let lowest: Float = -100

    /// 空調などの低い音を弱めてから測る。音のない所と、声のある所の差が大きくなる。
    public static func decibels(_ samples: UnsafePointer<Float>, count: Int) -> Float {
        guard count > 1 else { return lowest }
        let length = count - 1
        var changes = [Float](repeating: 0, count: length), factor: Float = -0.97, power: Float = 0
        // 前の音との差を取ると、低い音が弱まる
        vDSP_vsma(samples, 1, &factor, samples + 1, 1, &changes, 1, vDSP_Length(length))
        vDSP_measqv(changes, 1, &power, vDSP_Length(length))
        return max(10 * log10(power), lowest)
    }

    public static func decibels(of buffer: AVAudioPCMBuffer) -> Float {
        let count = Int(buffer.frameLength)
        if let samples = buffer.floatChannelData?[0] { return decibels(samples, count: count) }
        guard let samples = buffer.int16ChannelData?[0], count > 1 else { return lowest }
        var values = [Float](repeating: 0, count: count), scale: Float = 1 / 32_768
        values.inPlace { pointer in
            vDSP_vflt16(samples, 1, pointer, 1, vDSP_Length(count))
            vDSP_vsmul(pointer, 1, &scale, pointer, 1, vDSP_Length(count))
        }
        return decibels(values, count: count)
    }
}

extension Array where Element == Float {
    /// 自分を読んで自分に書く計算をする。同じ配列を、読む所と書く所の両方に渡すことは、Swift では許されない。
    mutating func inPlace(_ work: (UnsafeMutablePointer<Float>) -> Void) {
        withUnsafeMutableBufferPointer { buffer in
            if let base = buffer.baseAddress { work(base) }
        }
    }
}

/// 録音に声が入っているかを見分ける。
/// 音の大きさそのものは、iPad と置き方で変わるので、いつも鳴っている音と、声との差で考える。
public struct VoiceMeter: Equatable, Sendable {
    public enum Hearing: Equatable, Sendable {
        /// 始めたばかりで、まだ分からない
        case unknown
        case clear
        /// 声が小さいか、まわりの音が大きい
        case faint
        /// 声が聞こえない
        case quiet
        /// マイクに音が入っていない
        case silent

        /// 録音中に知らせること。isEarly は、録り始めてすぐの時。
        public func warning(isEarly: Bool) -> String? {
            switch self {
            case .unknown, .clear: nil
            case .faint: "声が小さく聞こえます。もっと近くか、上に物がない所に置いてください。"
            // 自習や小テストの時は、声がしないのが普通
            case .quiet: isEarly ? "まだ声が聞こえません。授業が始まっても消えなければ、置き場所を変えてください。" : nil
            case .silent: "マイクに音が入っていません。マイクをふさいでいないか、ほかのマイクになっていないかを確かめてください。"
            }
        }
    }

    /// 初めの何秒かは、聞こえなくても知らせない
    static let patience = 15.0
    /// これより差が小さいと、文字起こしの間違いが目立って増える（dB）
    public static let least: Float = 12
    /// 何秒分を見て決めるか
    private static let span = 30
    /// いつも鳴っている音より、これだけ大きければ声と考える（dB）
    private static let margin: Float = 8

    /// 1 秒ごとの、音の大きさを小さい順に並べたもの
    private var parts: [[Float]] = []
    private var current: [Float] = []
    private var filled = 0.0
    public private(set) var time = 0.0
    public private(set) var hearing = Hearing.unknown
    /// 声と、いつも鳴っている音との差（dB）
    public private(set) var difference: Float = 0
    /// 最後に声が聞こえた時刻
    public private(set) var lastVoice: Double?
    /// 声が聞こえた長さの合計（秒）
    public private(set) var spoken = 0.0
    /// 最後の 3 秒のうち、声が聞こえた秒数
    public private(set) var recent = 0

    public init() {}

    /// level は、length 秒の音の大きさ（dB）。end は、録音の始めからの秒数。
    public mutating func add(_ level: Float, length: Double, end: Double) {
        current.append(level)
        filled += length
        time = end
        guard filled >= 1 else { return }
        parts.append(current.sorted())
        if parts.count > VoiceMeter.span { parts.removeFirst() }
        current = []
        measure(filled)
        filled = 0
    }

    private mutating func measure(_ length: Double) {
        let all = parts.flatMap { $0 }.sorted()
        let floor = all[all.count / 10], top = all[all.count * 9 / 10]
        difference = top - floor
        // 物音は短いので、1 秒の中の 3 割より長く続いた音だけを数える
        let voices = parts.map { $0[$0.count * 7 / 10] >= floor + VoiceMeter.margin }
        recent = voices.suffix(3).filter { $0 }.count
        if voices.last == true {
            lastVoice = time
            spoken += length
        }
        if Double(parts.count) < VoiceMeter.patience {
            hearing = .unknown
        } else if top < -85 {
            hearing = .silent
        } else if voices.filter({ $0 }).count < 4 {
            hearing = .quiet
        } else {
            hearing = difference < VoiceMeter.least ? .faint : .clear
        }
    }

    /// マイクが変わった時などに、音の大きさを覚え直す
    public mutating func restart() {
        parts = []
        current = []
        filled = 0
        recent = 0
        hearing = .unknown
    }

    /// 音の並びを、まとめて調べる。length は、1 つ分の秒数。
    public static func measure(_ levels: [Float], length: Double) -> VoiceMeter {
        var meter = VoiceMeter()
        for (index, level) in levels.enumerated() { meter.add(level, length: length, end: Double(index + 1) * length) }
        return meter
    }
}

/// 授業が早く終わったかどうかを、声が聞こえなくなってからの長さで決める。
/// 終わりの小テストなどのこともあるので、書くのを休んだ後も音は聞いておき、声がしたら、その少し前から録音を続ける。
public enum EarlyEnd {
    /// 声がしなくなってから、休むまでの秒数
    static let silence = 300.0
    /// 終わりの時刻の、何秒前から調べるか
    public static let window = 900.0

    /// lastVoice は、最後に声が聞こえた時刻。spoken は、声が聞こえた長さの合計。
    /// remaining は、時間割の授業の終わりまでの秒数。時間割にない録音では nil。
    public static func isOver(time: Double, lastVoice: Double?, spoken: Double, remaining: Double?) -> Bool {
        // 声がよく聞こえない置き方の時は、聞こえないだけかもしれないので休まない
        guard let lastVoice, spoken >= 60 else { return false }
        guard let remaining else { return time - lastVoice >= silence * 2 }
        return remaining <= window && time - lastVoice >= silence
    }
}

/// 録音の、音の大きさの移り変わり
public enum Loudness {
    /// length 秒ごとの大きさ（dB）
    public static func levels(of url: URL, every length: Double) throws -> [Float] {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1) else { throw AudioError.conversion }
        let reader = try AudioReader(url: url, format: format)
        let size = max(Int(length * format.sampleRate), 2)
        var levels: [Float] = [], rest: [Float] = []
        while let buffer = reader.next() {
            guard let samples = buffer.floatChannelData?[0] else { continue }
            rest += Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
            let count = rest.count / size
            for index in 0..<count {
                levels.append(rest.withUnsafeBufferPointer { SoundLevel.decibels($0.baseAddress! + index * size, count: size) })
            }
            rest.removeFirst(count * size)
        }
        if let error = reader.error { throw error }
        return levels
    }
}
