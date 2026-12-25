import Accelerate
import AVFoundation
import Foundation
import MinutesEngine

/// 同じ授業を 2 台で録った録音を合わせる。声の大きさの移り変わりから時刻をそろえ、半秒ごとによく聞こえる方を使う。
public enum RecordingMerger {
    public enum Failure: LocalizedError {
        case different

        public var errorDescription: String? { "2 つの録音に、同じ声が見つかりませんでした。" }
    }

    /// 2 つの録音の時刻の関係。相手の録音の t 秒は、自分の録音の offset + t × (1 + drift) 秒。
    public struct Alignment: Equatable, Sendable {
        public var offset: Double
        /// 時計の進み方の違い
        var drift = 0.0

        /// 自分の録音の time 秒が、相手の録音の何秒か
        public func other(_ time: Double) -> Double { (time - offset) / (1 + drift) }
        public func own(_ time: Double) -> Double { offset + time * (1 + drift) }
    }

    /// 合わせた結果
    public struct Result: Equatable, Sendable {
        /// 合わせた録音が、自分の録音の何秒の所から始まるか。相手が先に録り始めていれば、マイナスになる。
        public var start: Double
        /// 相手の録音を使った割合
        public var share: Double

        public init(start: Double, share: Double) {
            self.start = start
            self.share = share
        }
    }

    /// 大きさを測る細かさ（秒）
    public static let step = 0.01
    /// どちらを使うかを決める長さ（秒）
    private static let part = 0.5

    /// a（自分の録音）と b を合わせて、CAF に書く
    public static func merge(_ a: URL, _ b: URL, into target: URL) throws -> Result {
        let mine = try samples(of: a), theirs = try samples(of: b)
        let own = levels(mine), other = levels(theirs)
        guard let alignment = align(own, other) else { throw Failure.different }
        try Task.checkCancellation()

        let rate = RecordingFile.format.sampleRate, size = Int(part * rate)
        let ownEnd = Double(mine.count) / rate, otherEnd = alignment.own(Double(theirs.count) / rate)
        let start = min(0, alignment.offset), end = max(ownEnd, otherEnd)
        let choice = choose(own, other, alignment: alignment, start: start, count: Int(((end - start) / part).rounded(.up)))

        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
        let file = try RecordingFile(url: target)
        var mixer = Mixer(own: mine, other: theirs, gain: pow(10, choice.gain / 20))
        for (index, isOther) in choice.usesOther.enumerated() {
            let time = start + Double(index) * part, place = Int(((isOther ? alignment.other(time) : time) * rate).rounded())
            guard let buffer = AVAudioPCMBuffer(pcmFormat: RecordingFile.format, frameCapacity: AVAudioFrameCount(size)) else { throw AudioError.conversion }
            mixer.write(other: isOther, from: place, count: size, to: buffer)
            try file.append(buffer)
            if index % 200 == 0 { try Task.checkCancellation() }
        }
        try file.finish()
        return Result(start: start, share: Double(choice.usesOther.filter { $0 }.count) / Double(max(choice.usesOther.count, 1)))
    }

    // MARK: 読む

    private static func samples(of url: URL) throws -> [Int16] {
        let reader = try AudioReader(url: url, format: RecordingFile.format)
        var samples: [Int16] = []
        samples.reserveCapacity(Int(reader.duration * RecordingFile.format.sampleRate) + 16_000)
        while let buffer = reader.next() {
            if let data = buffer.int16ChannelData?[0] { samples.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(buffer.frameLength))) }
        }
        if let error = reader.error { throw error }
        return samples
    }

    public static func levels(_ samples: [Int16]) -> [Float] {
        let size = Int(step * RecordingFile.format.sampleRate)
        var values = [Float](repeating: 0, count: size), scale: Float = 1 / 32_768
        return samples.withUnsafeBufferPointer { source -> [Float] in
            guard let base = source.baseAddress else { return [] }
            return (0..<source.count / size).map { index -> Float in
                values.inPlace { pointer in
                    vDSP_vflt16(base + index * size, 1, pointer, 1, vDSP_Length(size))
                    vDSP_vsmul(pointer, 1, &scale, pointer, 1, vDSP_Length(size))
                }
                return SoundLevel.decibels(values, count: size)
            }
        }
    }

    // MARK: 時刻をそろえる

    /// 2 つの録音の、時刻の関係。同じ声が見つからなければ nil。
    static func align(_ own: [Float], _ other: [Float]) -> Alignment? {
        // まず、0.05 秒の細かさで、録音全体の中から探す
        let ratio = 5, roughOwn = shape(average(own, ratio), span: 40), roughOther = shape(average(other, ratio), span: 40)
        // ずれている分だけ動かして探せるように、短い方の半分より長くしない
        let length = min(1200, roughOwn.count / 2, roughOther.count / 2)
        guard length >= 200 else { return nil }
        let count = max(1, min(12, roughOther.count / length))
        let found = (0..<count).compactMap { index -> (offset: Int, score: Float)? in
            let start = (roughOther.count - length) * index / max(count - 1, 1)
            return match(Array(roughOther[start..<start + length]), in: roughOwn).map { (offset: $0.place - start, score: $0.score) }
        }
        func near(_ offset: Int) -> [(offset: Int, score: Float)] { found.filter { abs($0.offset - offset) <= 8 } }
        func total(_ offset: Int) -> Float { near(offset).reduce(0) { $0 + $1.score } }
        guard let best = found.max(by: { total($0.offset) < total($1.offset) }) else { return nil }
        let same = near(best.offset), mean = total(best.offset) / Float(same.count)
        // 1 か所だけが合う時は、たまたま似ているだけのことがある。短い録音で、試せる所が少ない時だけ、よく合えば認める。
        guard same.count > 1 && mean > 0.25 || found.count <= 2 && mean > 0.45 else { return nil }
        return refine(own, other, near: best.offset * ratio)
    }

    /// 0.01 秒より細かく合わせ、時計の進み方の違いも調べる
    private static func refine(_ own: [Float], _ other: [Float], near base: Int) -> Alignment? {
        let fineOwn = shape(own, span: 200), fineOther = shape(other, span: 200), width = 2000, reach = 60
        let first = max(0, reach - base), last = min(fineOther.count, fineOwn.count - base - reach) - width
        guard last >= first else { return Alignment(offset: Double(base) * step) }
        let count = min(40, (last - first) / width + 1)
        var points: [(other: Double, own: Double)] = []
        for index in 0..<count {
            let start = first + (last - first) * index / max(count - 1, 1), from = start + base - reach
            guard let found = match(Array(fineOther[start..<start + width]), in: Array(fineOwn[from..<from + width + reach * 2])), found.score > 0.3 else { continue }
            let middle = Double(start) + Double(width) / 2
            points.append((other: middle * step, own: (middle + Double(base - reach) + found.exact) * step))
        }
        guard let head = points.first, let tail = points.last else { return nil }
        var drift = 0.0
        if points.count > 5, tail.other - head.other > 300 {
            var slopes: [Double] = []
            for (index, a) in points.enumerated() {
                for b in points[(index + 1)...] where b.other - a.other > 60 { slopes.append((b.own - a.own) / (b.other - a.other) - 1) }
            }
            let middle = median(slopes)
            // 時計の違いは、1 時間で 1 秒もない
            if abs(middle) < 3e-4 { drift = middle }
        }
        return Alignment(offset: median(points.map { $0.own - $0.other * (1 + drift) }), drift: drift)
    }

    /// template と、いちばん形の似ている所。exact は、標本より細かく見た場所。
    private static func match(_ template: [Float], in signal: [Float]) -> (place: Int, exact: Double, score: Float)? {
        let length = template.count, count = signal.count - length + 1
        guard length > 1, count > 0 else { return nil }
        var mean: Float = 0, power: Float = 0
        vDSP_meanv(template, 1, &mean, vDSP_Length(length))
        let centered = template.map { $0 - mean }
        vDSP_svesq(centered, 1, &power, vDSP_Length(length))
        var products = [Float](repeating: 0, count: count)
        vDSP_conv(signal, 1, centered, 1, &products, 1, vDSP_Length(count), vDSP_Length(length))
        // それぞれの場所の、大きさのばらつきで割る
        var sum = 0.0, squares = 0.0
        for value in signal[0..<length] {
            sum += Double(value)
            squares += Double(value) * Double(value)
        }
        var scores = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let spread = squares - sum * sum / Double(length)
            scores[index] = products[index] / (sqrt(power * Float(max(spread, 1e-3))) + 1e-6)
            guard index + 1 < count else { break }
            let old = Double(signal[index]), new = Double(signal[index + length])
            sum += new - old
            squares += new * new - old * old
        }
        guard let place = scores.indices.max(by: { scores[$0] < scores[$1] }) else { return nil }
        var exact = Double(place)
        if place > 0, place < count - 1 {
            // 前後の値から、山の頂上の場所を求める
            let before = Double(scores[place - 1]), after = Double(scores[place + 1]), curve = before - 2 * Double(scores[place]) + after
            if curve < 0 { exact += (before - after) / (2 * curve) }
        }
        return (place: place, exact: exact, score: scores[place])
    }

    private static func average(_ values: [Float], _ count: Int) -> [Float] {
        (0..<values.count / count).map { index in values[(index * count)..<((index + 1) * count)].reduce(0, +) / Float(count) }
    }

    /// 音の大きさから、ゆっくりした変わり方を除く。雑音しかない所は、平らにする。
    private static func shape(_ levels: [Float], span: Int) -> [Float] {
        guard !levels.isEmpty else { return [] }
        let floor = percentile(levels, 0.1) + 3, values = levels.map { max($0, floor) }
        var sums = [0.0]
        sums.reserveCapacity(values.count + 1)
        for value in values { sums.append(sums[sums.count - 1] + Double(value)) }
        return values.indices.map { index in
            let low = max(0, index - span / 2), high = min(values.count, index + span / 2)
            return min(max(values[index] - Float((sums[high] - sums[low]) / Double(high - low)), -15), 15)
        }
    }

    private static func percentile(_ values: [Float], _ ratio: Double) -> Float {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[min(Int(Double(sorted.count) * ratio), sorted.count - 1)]
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
    }

    // MARK: どちらを使うかを決める

    public struct Choice: Equatable, Sendable {
        /// 半秒ごとに、相手の録音を使うなら true
        var usesOther: [Bool]
        /// 相手の録音を、自分の録音と同じ大きさにそろえる倍率（dB）
        var gain: Float

        public init(usesOther: [Bool], gain: Float) {
            self.usesOther = usesOther
            self.gain = gain
        }
    }

    /// start は、合わせた録音の始まり（自分の録音での秒数）
    public static func choose(_ own: [Float], _ other: [Float], alignment: Alignment, start: Double, count: Int) -> Choice {
        let size = Int((part / step).rounded())
        func piece(_ levels: [Float], at time: Double) -> ArraySlice<Float>? {
            let first = Int((time / step).rounded())
            // 半分より多く入っていなければ、録っていない所とする
            guard first > -size / 2, first + size / 2 <= levels.count else { return nil }
            return levels[max(first, 0)..<min(first + size, levels.count)]
        }
        let times = (0..<count).map { start + Double($0) * part }
        let mine = times.map { Part(piece(own, at: $0)) }, theirs = times.map { Part(piece(other, at: alignment.other($0))) }
        // 両方に声がある所の、大きさの違い
        let ownFloor = percentile(own, 0.1) + 8, otherFloor = percentile(other, 0.1) + 8
        let loud = (0..<count).filter { mine[$0].level > ownFloor && theirs[$0].level > otherFloor }
        let gaps = loud.map { Double(mine[$0].level - theirs[$0].level) }
        let gain = gaps.count > 5 ? Float(median(gaps)) : 0

        var usesOther: [Bool] = [], now: Bool?
        for index in 0..<count {
            let a = mine[index], b = theirs[index]
            guard a.isRecorded, b.isRecorded else {
                now = !a.isRecorded && b.isRecorded
                usesOther.append(now ?? false)
                continue
            }
            // 前後 15 秒で、声と雑音の差が大きい方を使う。何度も切り替わらないように、はっきり違う時だけ変える。
            let near = max(0, index - 30)...min(count - 1, index + 30)
            let (ownLow, ownHigh) = range(mine[near]), (otherLow, otherHigh) = range(theirs[near])
            let better = (otherHigh - otherLow) - (ownHigh - ownLow)
            var chosen = now ?? (better > 0)
            if better > 3 { chosen = true } else if better < -3 { chosen = false }
            now = chosen
            // 片方だけが大きい時は、近くの物音と考えて、もう片方を使う。片方に聞こえていない時も同じ。
            let extra = a.level - b.level - gain
            if !chosen, extra > 6 && b.level > otherLow + 6 || a.level < ownLow + 4 && b.level > otherLow + 12 {
                chosen = true
            } else if chosen, -extra > 6 && a.level > ownLow + 6 || b.level < otherLow + 4 && a.level > ownLow + 12 {
                chosen = false
            }
            usesOther.append(chosen)
        }
        return Choice(usesOther: usesOther, gain: gain)
    }

    /// 半秒の中の、音の大きさ
    private struct Part {
        var isRecorded = false
        var level = SoundLevel.lowest
        /// 静かな所と、大きい所
        var low = SoundLevel.lowest, high = SoundLevel.lowest

        init(_ levels: ArraySlice<Float>?) {
            guard let levels, !levels.isEmpty else { return }
            isRecorded = true
            let sorted = levels.sorted()
            low = sorted[sorted.count / 10]
            high = sorted[sorted.count * 9 / 10]
            var power: Float = 0
            for value in levels { power += pow(10, value / 10) }
            level = 10 * log10(power / Float(levels.count) + 1e-10)
        }
    }

    private static func range(_ parts: ArraySlice<Part>) -> (Float, Float) {
        let recorded = parts.filter(\.isRecorded)
        return (percentile(recorded.map(\.low), 0.25), percentile(recorded.map(\.high), 0.8))
    }

    // MARK: 書く

    /// 録音を切り替える所を、少しの間重ねて、ぷつっという音がしないようにする
    private struct Mixer {
        private static let fade = 320

        let own: [Int16], other: [Int16]
        /// 相手の録音の大きさをそろえる倍率
        let gain: Float
        private var isOther: Bool?
        /// 今使っている録音の、次に読む場所
        private var next = 0

        init(own: [Int16], other: [Int16], gain: Float) {
            self.own = own
            self.other = other
            self.gain = gain
        }

        mutating func write(other isOther: Bool, from place: Int, count: Int, to buffer: AVAudioPCMBuffer) {
            guard let target = buffer.int16ChannelData?[0] else { return }
            // 時計の違いで少しずつずれる分は、たまるまで直さない
            let isSame = self.isOther == isOther && abs(place - next) < 40, start = isSame ? next : place
            var new = read(isOther, from: start, count: count)
            if let old = self.isOther, !isSame {
                let tail = read(old, from: next, count: min(Mixer.fade, count))
                for index in tail.indices {
                    let ratio = Float(index) / Float(Mixer.fade)
                    new[index] = new[index] * ratio + tail[index] * (1 - ratio)
                }
            }
            var low: Float = -32_768, high: Float = 32_767
            new.inPlace { vDSP_vclip($0, 1, &low, &high, $0, 1, vDSP_Length(count)) }
            vDSP_vfixr16(new, 1, target, 1, vDSP_Length(count))
            buffer.frameLength = AVAudioFrameCount(count)
            self.isOther = isOther
            next = start + count
        }

        /// 録っていない所は、音のないままにする
        private func read(_ isOther: Bool, from place: Int, count: Int) -> [Float] {
            let samples = isOther ? other : own, first = max(place, 0), last = min(place + count, samples.count)
            var values = [Float](repeating: 0, count: count)
            guard first < last else { return values }
            samples.withUnsafeBufferPointer { source in
                values.withUnsafeMutableBufferPointer { target in
                    vDSP_vflt16(source.baseAddress! + first, 1, target.baseAddress! + (first - place), 1, vDSP_Length(last - first))
                }
            }
            if isOther {
                var scale = gain
                values.inPlace { vDSP_vsmul($0, 1, &scale, $0, 1, vDSP_Length(count)) }
            }
            return values
        }
    }
}
