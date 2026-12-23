import Foundation

/// 録音を頭から最後まで文字にする。
/// 20 秒ほどごとに話の切れ目で区切り、いくつかずつまとめて計算する。
final class HaasTranscriber {
    struct Piece: Equatable, Sendable {
        /// 録音の頭からの秒数
        var start: Double
        var end: Double
        var text: String
    }

    struct Options: Sendable {
        /// 「えー」「あのー」などを書かない
        var omitsFillers = true
        var words: [HaasVocabulary.Word] = []
    }

    /// 区切った音声
    private struct Clip {
        /// 録音の頭からの標本の数
        var start: Int
        var samples: [Float]
    }

    let config: HaasModel.Config
    private let spectrogram: HaasSpectrogram
    private let subsampling: HaasSubsampling
    private let encoder: HaasEncoder
    private let decoder: HaasDecoder
    private let tokenizer: HaasTokenizer
    /// 1 度に計算する音声の数。多いほど速いが、そのぶんメモリを使う。最初の文字が早く出るよう、初めだけ少なくする。
    private static let group = 16, firstGroup = 4

    init(url: URL) throws {
        let model = try HaasModel(url: url)
        config = model.config
        spectrogram = try HaasSpectrogram(model: model)
        subsampling = try HaasSubsampling(model: model)
        encoder = try HaasEncoder(model: model)
        decoder = try HaasDecoder(model: model)
        tokenizer = try HaasTokenizer(file: model.file)
    }

    /// read は続きの音声（16kHz、モノラル）を返し、終わったら nil を返す。
    /// checkpoint には、文字にし終えた所までの秒数と、新しくできた文を渡す。計算の合間に何度も呼ぶので、そこで待たせたり、エラーを投げて止めたりできる。
    func transcribe(_ options: Options = Options(), read: () throws -> [Float]?, checkpoint: (Double, [Piece]) throws -> Void) throws -> [Piece] {
        let mode = options.omitsFillers ? config.modes.firstIndex(of: "intended") ?? 0 : 0
        let vocabulary = HaasVocabulary(options.words)
        let tree = vocabulary.map { vocabulary in
            HaasWordTree(vocabulary.spellings.flatMap(tokenizer.forms), strength: vocabulary.strength, vocabulary: config.vocabulary)
        }
        var text = HaasText(), shown = 0
        var waiting = Clip(start: 0, samples: []), isEnd = false
        while true {
            var clips: [Clip] = []
            let group = text.scalars.isEmpty ? Self.firstGroup : Self.group
            while clips.count < group, let clip = try cut(&waiting, &isEnd, read) { clips.append(clip) }
            guard let first = clips.first, let last = clips.last else { break }
            let start = seconds(first.start), end = seconds(last.start + last.samples.count)
            for part in try hear(clips, mode: mode, vocabulary, tree, checkpoint: { try checkpoint(start + $0 * (end - start), []) }) {
                text.join(part)
            }
            // 最後の文は、次の音声へ続いているかもしれない
            let sentences = Self.split(text, secondsPerFrame: config.secondsPerFrame).dropLast()
            try checkpoint(end, Array(sentences.dropFirst(shown)))
            shown = sentences.count
        }
        return Self.split(text, secondsPerFrame: config.secondsPerFrame)
    }

    private func seconds(_ samples: Int) -> Double { Double(samples) / Double(config.sampleRate) }

    // MARK: 区切る

    /// 次の音声を切り出す。文の途中で切るとその文を聞き落とすことがあるので、8〜24 秒の中でいちばん長い間（ま）で切る。
    private func cut(_ waiting: inout Clip, _ isEnd: inout Bool, _ read: () throws -> [Float]?) throws -> Clip? {
        // 10 ミリ秒ずつ見る
        let step = config.sampleRate / 100, earliest = 800, latest = 2400
        // 最後に短い切れ端が残ると聞き取りにくいので、少し長くてもまとめる
        let limit = (latest + 400) * step
        while !isEnd, waiting.samples.count <= limit {
            if let samples = try read() { waiting.samples += samples } else { isEnd = true }
        }
        guard waiting.samples.count > limit else {
            defer { waiting.samples = [] }
            return waiting.samples.isEmpty ? nil : waiting
        }
        let strengths = waiting.samples.withUnsafeBufferPointer { samples in
            (0..<latest).map { MiniMath.sumOfSquares(samples.baseAddress! + $0 * step, count: step) }
        }
        let place = Self.longestPause(strengths, from: earliest) * step
        let clip = Clip(start: waiting.start, samples: Array(waiting.samples[..<place]))
        waiting = Clip(start: waiting.start + place, samples: Array(waiting.samples[place...]))
        return clip
    }

    /// strengths（10 ミリ秒ごとの音の強さ）の earliest 番目から後ろで、いちばん長い間の真ん中
    static func longestPause(_ strengths: [Float], from earliest: Int) -> Int {
        // 前後 2 つずつとならして、子音の前などのとても短い弱まりを除く
        let smooth = strengths.indices.map { strengths[max($0 - 2, 0)...min($0 + 2, strengths.count - 1)].reduce(0, +) / 5 }
        // いつも鳴っている音（下から 1/20）の 6 倍まで。まわりがうるさい時は、声（上から 1/20）との真ん中までに抑える。
        let sorted = smooth.sorted(), floor = sorted[sorted.count / 20]
        let quiet = min(floor * 6, (floor * sorted[sorted.count - 1 - sorted.count / 20]).squareRoot())
        var best = earliest..<earliest, start = earliest
        for index in earliest...smooth.count {
            if index < smooth.count, smooth[index] <= quiet { continue }
            if index - start >= best.count { best = start..<index }
            start = index + 1
        }
        if best.count >= 20 { return best.lowerBound + best.count / 2 }
        // 0.2 秒以上の間がなければ、いちばん静かな 0.1 秒の真ん中
        func strength(_ index: Int) -> Float { strengths[index..<index + 10].reduce(0, +) }
        var quietest = earliest
        for index in earliest...strengths.count - 10 where strength(index) < strength(quietest) { quietest = index }
        return quietest + 5
    }

    // MARK: 聞く

    /// 音声ごとの文字。時刻は、録音の頭からのコマ数に直して返す。
    private func hear(
        _ clips: [Clip], mode: Int, _ vocabulary: HaasVocabulary?, _ tree: HaasWordTree?, checkpoint: (Double) throws -> Void
    ) throws -> [HaasText] {
        let entered = HaasMath.map(clips.count) { index in spectrogram(clips[index].samples[...]).map { subsampling($0) } }
        let valid = clips.indices.filter { entered[$0] != nil }
        let outputs = try encoder(valid.compactMap { entered[$0] }, checkpoint: { try checkpoint($0 * 0.95) })
        try checkpoint(0.95)
        // 用語は、声がある所だけで選びやすくする
        let peaks = HaasMath.map(vocabulary == nil ? 0 : clips.count) { loudness(clips[$0].samples) }
        let floor = min(0.012, (peaks.max() ?? 0) * 0.1)
        return HaasMath.map(valid.count) { index in
            let number = valid[index], output = outputs[index]
            var text = tokenizer.text(decoder.decode(output, mode: mode))
            if let vocabulary {
                if let tree, peaks[number] >= floor {
                    text = vocabulary.merge(plain: text, boosted: tokenizer.text(decoder.decode(output, mode: mode, words: tree)))
                }
                text = vocabulary.format(text)
            }
            let start = clips[number].start / config.samplesPerFrame
            text.frames = text.frames.map { $0 + start }
            return text
        }
    }

    /// 30 ミリ秒ごとに見た、いちばん大きい音量
    private func loudness(_ samples: [Float]) -> Float {
        let window = config.sampleRate * 3 / 100
        var peak: Float = 0
        samples.withUnsafeBufferPointer { samples in
            for start in stride(from: 0, to: samples.count, by: window) {
                peak = max(peak, MiniMath.sumOfSquares(samples.baseAddress! + start, count: min(window, samples.count - start)))
            }
        }
        return (peak / Float(window)).squareRoot()
    }

    // MARK: 文に分ける

    /// 文の終わり、長い間（ま）、長くなった時の読点で分ける
    static func split(_ text: HaasText, secondsPerFrame: Double) -> [Piece] {
        let marks = Set("、。？！?!,.」』）)".unicodeScalars), ends = Set("。？！?!".unicodeScalars)
        var pieces: [Piece] = [], part = HaasText()
        // 最後に声が聞こえたコマ。句読点は、次の声が始まってから書かれることがあるので数えない。
        var last = 0, isOver = false
        func finish() {
            if let first = part.frames.first, part.scalars.contains(where: { !marks.contains($0) && !$0.properties.isWhitespace }) {
                pieces.append(Piece(
                    start: Double(first) * secondsPerFrame, end: Double(last + 1) * secondsPerFrame,
                    text: part.string.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
            part = HaasText()
        }
        for (scalar, frame) in zip(text.scalars, text.frames) {
            if marks.contains(scalar) {
                if ends.contains(scalar) || (scalar == "、".scalar && part.scalars.count >= 80) { isOver = true }
            } else {
                if isOver || Double(frame - last) * secondsPerFrame >= 2 { finish() }
                (last, isOver) = (frame, false)
            }
            part.append(scalar, at: frame)
        }
        finish()
        return pieces
    }
}
