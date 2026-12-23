import Foundation

/// 録音を頭から最後まで文字にする。
/// 20 秒ほどごとに話の切れ目で区切り、いくつかずつまとめて計算する。
final class HaasTranscriber {
    struct Piece: Equatable, Sendable {
        /// 録音の頭からの秒数
        var start: Double
        var end: Double
        /// 「えー」「あのー」などを省いた文
        var text: String
        /// 省かずに全部書いた文。text と同じ時は nil。
        var full: String? = nil
        /// text の中で、聞き取りに自信がない言葉
        var doubts: [String] = []
    }

    struct Options: Sendable {
        var words: [HaasVocabulary.Word] = []
        /// 1 度に計算する音声の数。多いほど速いが、そのぶんメモリを使う。
        var group = 16
    }

    /// 途中まで聞いた所。アプリが終わっても、ここから続けられる。
    struct Progress: Codable, Equatable, Sendable {
        /// 次に聞く所（録音の頭からの標本の数）
        var next = 0
        var text = HaasText()
        /// 「えー」などを省かなかった方
        var full = HaasText()
    }

    /// 1 つの音声を聞き取ったもの
    private struct Heard {
        var text: HaasText
        var full: HaasText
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
    /// 最初の文字が早く出るよう、初めだけ、1 度に計算する音声を少なくする
    private static let firstGroup = 4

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
    /// 前に save で受け取った所から続ける時は、それを progress に渡し、read は progress.next の続きの音声を返す。
    func transcribe(
        _ options: Options = Options(), from progress: Progress = Progress(), read: () throws -> [Float]?,
        save: (Progress) throws -> Void = { _ in }, checkpoint: (Double, [Piece]) throws -> Void
    ) throws -> [Piece] {
        let vocabulary = HaasVocabulary(options.words)
        let tree = vocabulary.map { vocabulary in
            HaasWordTree(vocabulary.spellings.flatMap(tokenizer.forms), strength: vocabulary.strength, vocabulary: config.vocabulary)
        }
        var progress = progress, shown = 0
        var waiting = Clip(start: progress.next, samples: []), isEnd = false
        func show(_ time: Double) throws {
            // 最後の文は、次の音声へ続いているかもしれない
            let sentences = pieces(progress).dropLast()
            try checkpoint(time, Array(sentences.dropFirst(shown)))
            shown = sentences.count
        }
        if progress.next > 0 { try show(seconds(progress.next)) }
        while true {
            var clips: [Clip] = []
            let group = progress.text.scalars.isEmpty ? min(Self.firstGroup, options.group) : options.group
            while clips.count < group, let clip = try cut(&waiting, &isEnd, read) { clips.append(clip) }
            guard let first = clips.first, let last = clips.last else { break }
            let start = seconds(first.start), end = seconds(last.start + last.samples.count)
            for part in try hear(clips, vocabulary, tree, checkpoint: { try checkpoint(start + $0 * (end - start), []) }) {
                progress.text.join(part.text)
                progress.full.join(part.full)
            }
            progress.next = waiting.start
            try save(progress)
            try show(end)
        }
        return pieces(progress)
    }

    private func pieces(_ progress: Progress) -> [Piece] {
        Self.split(progress.text, full: progress.full, secondsPerFrame: config.secondsPerFrame)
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
            let last = waiting
            waiting = Clip(start: last.start + last.samples.count, samples: [])
            return last.samples.isEmpty ? nil : last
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
        _ clips: [Clip], _ vocabulary: HaasVocabulary?, _ tree: HaasWordTree?, checkpoint: (Double) throws -> Void
    ) throws -> [Heard] {
        // 0 番の書き方は「えー」なども全部書く。省く書き方がないモデルでは、どちらも同じになる。
        let mode = config.modes.firstIndex(of: "intended") ?? 0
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
            var full = mode == 0 ? text : tokenizer.text(decoder.decode(output, mode: 0))
            if let vocabulary {
                if let tree, peaks[number] >= floor {
                    text = vocabulary.merge(plain: text, boosted: tokenizer.text(decoder.decode(output, mode: mode, words: tree)))
                }
                text = vocabulary.format(text)
                full = vocabulary.format(full)
            }
            full = text.restoring(full)
            let start = clips[number].start / config.samplesPerFrame
            text.frames = text.frames.map { $0 + start }
            full.frames = full.frames.map { $0 + start }
            return Heard(text: text, full: full)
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

    private static let marks = Set("、。？！?!,.」』）)".unicodeScalars)

    /// これより自信がない文字を含む言葉に、印を付ける
    static let doubtful: Float = 0.5

    /// 文の終わり、長い間（ま）、長くなった時の読点で分ける。full は、「えー」などを省かなかった方。
    static func split(_ text: HaasText, full: HaasText? = nil, secondsPerFrame: Double) -> [Piece] {
        let ends = Set("。？！?!".unicodeScalars)
        var pieces: [Piece] = [], part = HaasText()
        // full の、まだ使っていない所
        var place = 0
        /// frame までに聞こえた、省かなかった方の文
        func spoken(until frame: Int) -> String? {
            guard let full else { return nil }
            var words = HaasText()
            while place < full.scalars.count, full.frames[place] <= frame || marks.contains(full.scalars[place]) {
                words.append(full, place..<place + 1)
                place += 1
            }
            return words.string.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // 最後に声が聞こえたコマ。句読点は、次の声が始まってから書かれることがあるので数えない。
        var last = 0, isOver = false
        func finish() {
            if let first = part.frames.first, part.scalars.contains(where: { !marks.contains($0) && !$0.properties.isWhitespace }) {
                let words = part.string.trimmingCharacters(in: .whitespacesAndNewlines), all = spoken(until: last)
                pieces.append(Piece(
                    start: Double(first) * secondsPerFrame, end: Double(last + 1) * secondsPerFrame,
                    text: words, full: all == words ? nil : all, doubts: doubts(in: part)))
            }
            part = HaasText()
        }
        for ((scalar, frame), trust) in zip(zip(text.scalars, text.frames), text.trusts) {
            if marks.contains(scalar) {
                if ends.contains(scalar) || (scalar == "、".scalar && part.scalars.count >= 80) { isOver = true }
            } else {
                if isOver || Double(frame - last) * secondsPerFrame >= 2 { finish() }
                (last, isOver) = (frame, false)
            }
            part.append(scalar, at: frame, trust: trust)
        }
        finish()
        // 最後の「えーと」など、後に文が続かなかったもの
        if let rest = spoken(until: .max), !rest.isEmpty, let end = pieces.indices.last {
            pieces[end].full = (pieces[end].full ?? pieces[end].text) + rest
        }
        return pieces
    }

    /// 自信がない文字を含む、漢字・カタカナ・英字の言葉。ひらがなは、間違っていても意味が通ることが多いので選ばない。
    private static func doubts(in text: HaasText) -> [String] {
        var words: [String] = []
        for run in HaasWordForm.runs(of: text.scalars) where run.contains(where: { text.trusts[$0] < doubtful }) {
            let word = String(String.UnicodeScalarView(text.scalars[run]))
            if !words.contains(word) { words.append(word) }
        }
        return words
    }
}
