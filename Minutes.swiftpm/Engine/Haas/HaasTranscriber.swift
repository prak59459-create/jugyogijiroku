import Foundation

/// 録音を頭から最後まで文字にする。
/// 20 秒ほどごとに話の切れ目で区切り、いくつかずつまとめて計算する。
public final class HaasTranscriber {
    public struct Piece: Equatable, Sendable {
        /// 録音の頭からの秒数
        public var start: Double
        public var end: Double
        /// 「えー」「あのー」などを省いた文
        public var text: String
        /// 省かずに全部書いた文。text と同じ時は nil。
        public var full: String? = nil
        /// text の中で、聞き取りに自信がない言葉
        public var doubts: [String] = []

        public init(start: Double, end: Double, text: String, full: String? = nil, doubts: [String] = []) {
            self.start = start
            self.end = end
            self.text = text
            self.full = full
            self.doubts = doubts
        }
    }

    public struct Options: Sendable {
        public var words: [HaasVocabulary.Word] = []
        /// 1 度に計算する音声の数。多いほど速いが、そのぶんメモリを使う。
        public var group = 16
        /// 録音の音量をそろえ、部屋の響きを弱めてから聞く
        var cleans = true

        public init(words: [HaasVocabulary.Word] = [], group: Int = 16, cleans: Bool = true) {
            self.words = words
            self.group = group
            self.cleans = cleans
        }
    }

    /// もう 1 度聞く所
    public struct Part: Equatable, Sendable {
        /// 録音の頭からの秒数
        public var span: Range<Double>
        /// 渡した声紋の人の声だけを追う
        public var isFollowed = false

        public init(span: Range<Double>, isFollowed: Bool = false) {
            self.span = span
            self.isFollowed = isFollowed
        }
    }

    /// 途中まで聞いた所。アプリが終わっても、ここから続けられる。
    public struct Progress: Codable, Equatable, Sendable {
        /// 次に聞く所（録音の頭からの標本の数）
        public var next = 0
        public var text = HaasText()
        /// 「えー」などを省かなかった方
        public var full = HaasText()
        /// もう 1 度聞き終えた所（標本の数）
        public var again: Int?
        /// もう 1 度聞く時に区切れる、文の切れ目（コマの番号）。聞き直して文が変わっても、同じ所で区切る。
        var breaks: [Int]?

        public init() {}
    }

    /// 1 つの音声を聞き取ったもの
    private struct Heard {
        /// 渡した音声の中の番号
        var number: Int
        var text: HaasText
        var full: HaasText
    }

    /// 区切った音声
    private struct Clip {
        /// 録音の頭からの標本の数
        var start: Int
        var samples: [Float]
        /// 1 人の声だけを追う
        var isFollowed = false
    }

    public let config: HaasModel.Config
    private let spectrogram: HaasSpectrogram
    private let subsampling: HaasSubsampling
    private let encoder: HaasEncoder
    private let decoder: HaasDecoder
    private let tokenizer: HaasTokenizer
    /// 最初の文字が早く出るよう、初めだけ、1 度に計算する音声を少なくする
    private static let firstGroup = 4

    public init(url: URL) throws {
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
    public func transcribe(
        _ options: Options = Options(), from progress: Progress = Progress(), read: () throws -> [Float]?,
        save: (Progress) throws -> Void = { _ in }, checkpoint: (Double, [Piece]) throws -> Void
    ) throws -> [Piece] {
        let (vocabulary, tree) = hints(options)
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
            for part in try hear(clips, options, vocabulary, tree, checkpoint: { try checkpoint(start + $0 * (end - start), []) }) {
                progress.text.join(part.text)
                progress.full.join(part.full)
            }
            progress.next = waiting.start
            try save(progress)
            try show(end)
        }
        return pieces(progress)
    }

    public func pieces(_ progress: Progress) -> [Piece] {
        Self.split(progress.text, full: progress.full, secondsPerFrame: config.secondsPerFrame)
    }

    private func seconds(_ samples: Int) -> Double { Double(samples) / Double(config.sampleRate) }

    private func hints(_ options: Options) -> (HaasVocabulary?, HaasWordTree?) {
        let vocabulary = HaasVocabulary(options.words)
        let tree = vocabulary.map { vocabulary in
            HaasWordTree(vocabulary.spellings.flatMap(tokenizer.forms), strength: vocabulary.strength, vocabulary: config.vocabulary)
        }
        return (vocabulary, tree)
    }

    // MARK: もう 1 度聞く

    /// 渡せる声紋の長さ。1 人の声だけを追えないモデルでは 0。
    public var voiceSize: Int { config.voiceSize }
    /// もう 1 度聞く時の、1 つの長さの目安（秒）
    private static let length = 5.0
    /// これより短く（コマの数）は分けない。短すぎると、前後の言葉が分からず、聞き間違える。
    private static let least = 25
    /// これより短い所（コマの数）は、聞き直さない
    private static let shortest = 13
    /// 自信がこれより高い所は、聞き直してもほとんど変わらない
    private static let sure = -0.005

    /// spans（録音の頭からの秒数）のうち、はっきり聞き取れた順に count 個。声紋を作るのに使う。
    public func clearest(_ spans: [Range<Double>], in progress: Progress, count: Int) -> [Range<Double>] {
        let found = spans.map { span in (span: span, confidence: progress.text.confidence(progress.text.places(frames(span)))) }
        return found.sorted { $0.confidence > $1.confidence }.prefix(count).map(\.span)
    }

    /// parts（早い順）の所を、文の切れ目で短く区切って、もう 1 度聞く。区切り方が変わると、聞き落としや聞き間違いが直ることが多い。
    /// isFollowed の所では、声紋 print の人の声だけを追うので、まわりの話し声も混じりにくくなる。
    /// 前よりも自信がない所は、前の文を残す。read には、録音の頭からの標本の範囲を渡す。
    public func hearAgain(
        _ parts: [Part], following print: [Float]? = nil, _ options: Options = Options(), from progress: Progress,
        read: (Range<Int>) throws -> [Float], save: (Progress) throws -> Void = { _ in }, checkpoint: (Double) throws -> Void
    ) throws -> Progress {
        let size = config.samplesPerFrame, breaks = progress.breaks ?? self.breaks(in: progress)
        // 自信をもって聞き取れた所と、何も聞こえなかった所は、聞き直さない
        let places = divide(parts, at: breaks, in: progress).filter { place in
            let old = progress.text.places(place.frames)
            return !old.isEmpty && progress.text.confidence(old) < Self.sure
        }
        guard !places.isEmpty else { return progress }
        let print = print?.count == config.voiceSize ? print : nil, all = Double(places.count)
        let (vocabulary, tree) = hints(options)
        var progress = progress
        progress.breaks = breaks
        for start in stride(from: 0, to: places.count, by: options.group) {
            let group = Array(places[start..<min(start + options.group, places.count)])
            let clips = try group.map { place -> Clip in
                let samples = place.frames.lowerBound * size..<place.frames.upperBound * size
                return Clip(start: samples.lowerBound, samples: try read(samples), isFollowed: place.isFollowed)
            }
            let before = Double(start) / all, share = Double(group.count) / all
            for new in try hear(clips, options, vocabulary, tree, following: print, checkpoint: { try checkpoint(before + $0 * share) }) {
                improve(&progress, group[new.number].frames, new)
            }
            progress.again = (group.last?.frames.upperBound ?? 0) * size
            try save(progress)
            try checkpoint(before + share)
        }
        return progress
    }

    private func frames(_ span: Range<Double>) -> Range<Int> {
        let start = Int((span.lowerBound / config.secondsPerFrame).rounded()), end = Int((span.upperBound / config.secondsPerFrame).rounded())
        return start..<max(start, end)
    }

    /// 文と文の間の真ん中（コマの番号）
    private func breaks(in progress: Progress) -> [Int] {
        let sentences = pieces(progress)
        return zip(sentences, sentences.dropFirst()).map { before, after -> Int in
            Int(((before.end + after.start) / 2 / config.secondsPerFrame).rounded())
        }
    }

    /// 聞き直す所（コマの番号）。長ければ文の切れ目で分ける。短すぎる所と、もう聞き直した所は除く。
    private func divide(_ parts: [Part], at breaks: [Int], in progress: Progress) -> [(frames: Range<Int>, isFollowed: Bool)] {
        let done = (progress.again ?? 0) / config.samplesPerFrame, last = progress.next / config.samplesPerFrame
        guard done < last else { return [] }
        var places: [(frames: Range<Int>, isFollowed: Bool)] = []
        for part in parts {
            let whole = frames(part.span).clamped(to: done..<last)
            for range in Self.divide(whole, at: breaks, length: Self.length / config.secondsPerFrame) where range.count >= Self.shortest {
                places.append((range, part.isFollowed))
            }
        }
        return places
    }

    /// range を、length（コマの数）を超えそうな所で、文の切れ目 breaks（早い順）で分ける
    public static func divide(_ range: Range<Int>, at breaks: [Int], length: Double) -> [Range<Int>] {
        let inside = breaks.filter { range.lowerBound < $0 && $0 < range.upperBound }
        var ranges: [Range<Int>] = [], start = range.lowerBound
        for (index, place) in inside.enumerated() where place - start > least {
            let next = index + 1 < inside.count ? inside[index + 1] : range.upperBound
            guard Double(next - start) > length else { continue }
            ranges.append(start..<place)
            start = place
        }
        return ranges + [start..<range.upperBound]
    }

    /// 聞き直した文のほうがよければ、前の文と替える
    private func improve(_ progress: inout Progress, _ range: Range<Int>, _ new: Heard) {
        let old = progress.text.places(range)
        guard Self.isBetter(new.text, than: progress.text, old) else { return }
        progress.text.replace(old, with: new.text)
        progress.full.replace(progress.full.places(range), with: new.full)
    }

    /// 自信が下がったり、文が抜けたりした時は使わない（違う人の声紋で聞くと、そうなりやすい）。
    /// 値は、授業をまねた録音で、聞き間違いがいちばん減るものを選んだ。
    static func isBetter(_ new: HaasText, than text: HaasText, _ old: Range<Int>) -> Bool {
        guard !old.isEmpty, !new.scalars.isEmpty else { return false }
        func count(_ scalars: ArraySlice<Unicode.Scalar>) -> Int { scalars.filter { !HaasText.marks.contains($0) && !$0.properties.isWhitespace }.count }
        return Double(count(new.scalars[...])) >= 0.8 * Double(count(text.scalars[old]))
            && new.confidence(new.scalars.indices) >= text.confidence(old) - 0.05
    }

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
        // コマの境目に合わせておくと、後で同じ所を聞き直して、文を入れ替えられる
        let size = config.samplesPerFrame
        let place = (Self.longestPause(strengths, from: earliest) * step + size / 2) / size * size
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

    /// 音声ごとの文字。時刻は、録音の頭からのコマ数に直して返す。isFollowed の音声では、声紋 print の人の声だけを追う。
    private func hear(
        _ clips: [Clip], _ options: Options, _ vocabulary: HaasVocabulary?, _ tree: HaasWordTree?, following print: [Float]? = nil,
        checkpoint: (Double) throws -> Void
    ) throws -> [Heard] {
        // 0 番の書き方は「えー」なども全部書く。省く書き方がないモデルでは、どちらも同じになる。
        let mode = config.modes.firstIndex(of: "intended") ?? 0
        let entered = HaasMath.map(clips.count) { index in spectrogram(clips[index].samples[...], cleans: options.cleans).map { subsampling($0) } }
        let valid = clips.indices.filter { entered[$0] != nil }
        let inputs = valid.compactMap { entered[$0] }
        if let print {
            let followed = zip(valid, inputs).filter { index, _ in clips[index].isFollowed }.map { _, input in input }
            encoder.follow(print, in: followed)
        }
        let outputs = try encoder(inputs, checkpoint: { try checkpoint($0 * 0.95) })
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
            // 終わりの文字の時刻が、次の音声の始まりと重ならないようにする
            let clip = clips[number], start = clip.start / config.samplesPerFrame, last = (clip.start + clip.samples.count - 1) / config.samplesPerFrame
            text.frames = text.frames.map { min($0 + start, last) }
            full.frames = full.frames.map { min($0 + start, last) }
            return Heard(number: number, text: text, full: full)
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

    /// これより自信がない文字を含む言葉に、印を付ける
    public static let doubtful: Float = 0.5

    /// 文の終わり、長い間（ま）、長くなった時の読点で分ける。full は、「えー」などを省かなかった方。
    public static func split(_ text: HaasText, full: HaasText? = nil, secondsPerFrame: Double) -> [Piece] {
        let marks = HaasText.marks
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
                if HaasText.ends.contains(scalar) || (scalar == "、".scalar && part.scalars.count >= 80) { isOver = true }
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
