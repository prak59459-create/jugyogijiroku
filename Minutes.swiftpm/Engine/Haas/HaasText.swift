import Foundation

/// 文字と、それが聞こえた時刻（コマの番号）、どのくらい自信があるか（0 から 1）の並び
public struct HaasText: Equatable, Sendable {
    var scalars: [Unicode.Scalar]
    public var frames: [Int]
    var trusts: [Float]

    /// trusts を渡さなければ、どれも 1 にする
    init(scalars: [Unicode.Scalar] = [], frames: [Int] = [], trusts: [Float]? = nil) {
        self.scalars = scalars
        self.frames = frames
        self.trusts = trusts ?? Array(repeating: 1, count: scalars.count)
    }

    public var string: String { String(String.UnicodeScalarView(scalars)) }

    public mutating func append(_ scalar: Unicode.Scalar, at frame: Int, trust: Float = 1) {
        scalars.append(scalar)
        frames.append(frame)
        trusts.append(trust)
    }

    public mutating func append(_ other: HaasText, _ range: Range<Int>) {
        scalars += other.scalars[range]
        frames += other.frames[range]
        trusts += other.trusts[range]
    }

    /// 「えー」などを省いて聞き取った自分に、全部書いた full から、省いた所だけを足したもの。ほかの所の書き方は自分に合わせる。
    public func restoring(_ full: HaasText) -> HaasText {
        guard scalars != full.scalars else { return self }
        var result = HaasText()
        for edit in HaasDifference(scalars, full.scalars).edits {
            guard edit.new.count > edit.old.count else {
                result.append(self, edit.old)
                continue
            }
            // 2 回の聞き取りで時刻が少し違うことがあるので、次の文字より後にはしない
            let next = edit.old.upperBound < frames.count ? frames[edit.old.upperBound] : Int.max
            for index in edit.new { result.append(full.scalars[index], at: min(full.frames[index], next), trust: full.trusts[index]) }
        }
        return result
    }

    /// 句読点や閉じるかっこなど、前の文字に付くもの
    public static let marks = Set("、。？！?!,.」』）)".unicodeScalars)
    /// 文の終わりに付くもの
    public static let ends = Set("。？！?!".unicodeScalars)

    /// range のコマに聞こえた文字の場所。句読点は、次の声が始まってから書かれることがあるので、前の文字と一緒にする。
    public func places(_ range: Range<Int>) -> Range<Int> {
        func place(_ frame: Int) -> Int {
            // 時刻の順に並んでいるので、半分ずつに絞って探す
            var low = 0, high = frames.count
            while low < high {
                let middle = (low + high) / 2
                if frames[middle] < frame { low = middle + 1 } else { high = middle }
            }
            while low < scalars.count, HaasText.marks.contains(scalars[low]) { low += 1 }
            return low
        }
        let start = place(range.lowerBound)
        return start..<max(start, place(range.upperBound))
    }

    /// どのくらい自信があるか。文字ごとの自信の、対数の平均（0 がいちばん高い）。
    func confidence(_ range: Range<Int>) -> Double {
        guard !range.isEmpty else { return -.infinity }
        var sum = 0.0
        for trust in trusts[range] { sum += log(max(Double(trust), 0.005)) }
        return sum / Double(range.count)
    }

    /// range の文字を new に替える
    public mutating func replace(_ range: Range<Int>, with new: HaasText) {
        var range = range, new = new
        // 英語の単語の間の空白は残す
        if let first = scalars[range].first, first.properties.isWhitespace { range = range.lowerBound + 1..<range.upperBound }
        // 文の終わりの印がなくなると、次の人の文とつながってしまう
        if let end = scalars[range].last, HaasText.ends.contains(end), let last = new.scalars.last, !HaasText.marks.contains(last) {
            new.append(end, at: new.frames[new.frames.count - 1], trust: trusts[range.upperBound - 1])
        }
        scalars.replaceSubrange(range, with: new.scalars)
        frames.replaceSubrange(range, with: new.frames)
        trusts.replaceSubrange(range, with: new.trusts)
    }

    /// 区切って聞き取った続きをつなぐ。英語の途中で区切れた時は、単語がくっつかないように空白を入れる。
    public mutating func join(_ next: HaasText) {
        if let last = scalars.last, let first = next.scalars.first, let frame = next.frames.first, last.isASCII, first.isASCII,
           last.properties.isAlphabetic || last == ",".scalar || last == ".".scalar, first.properties.isAlphabetic {
            append(" ".scalar, at: frame)
        }
        append(next, next.scalars.indices)
    }
}

/// 途中まで聞き取った文字を、ファイルに書いておく時の形
extension HaasText: Codable {
    /// certainties は、0 から 1000 の自信。前の版では、trusts に 0 から 100 で書いていた。
    private enum CodingKeys: String, CodingKey { case text, frames, trusts, certainties }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let scalars = Array(try fields.decode(String.self, forKey: .text).unicodeScalars)
        let frames = try fields.decode([Int].self, forKey: .frames), new = try fields.decodeIfPresent([Int].self, forKey: .certainties)
        let values = try new ?? fields.decode([Int].self, forKey: .trusts), scale: Float = new == nil ? 100 : 1000
        guard frames.count == scalars.count, values.count == scalars.count else {
            throw DecodingError.dataCorruptedError(forKey: .frames, in: fields, debugDescription: "count")
        }
        self.init(scalars: scalars, frames: frames, trusts: values.map { Float($0) / scale })
    }

    public func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(string, forKey: .text)
        try fields.encode(frames, forKey: .frames)
        try fields.encode(trusts.map { Int(($0 * 1000).rounded()) }, forKey: .certainties)
    }
}

/// モデルの番号（ラベル）と文字を行き来する。
/// 番号の付け方は SentencePiece の BPE と同じ。言葉を番号に直す所は、Haas-ASR（Third Intelligence、Apache License 2.0）の TextEncoder を短く書き直したもの。
struct HaasTokenizer: Sendable {
    private enum Piece {
        case text([Unicode.Scalar])
        /// 1 文字を UTF-8 で分けた 1 バイト
        case byte(UInt8)
        case control
    }

    /// 言葉の始まりと空白を表す文字
    private static let mark = "\u{2581}".scalar

    private let pieces: [Piece]
    // Swift の文字列は「か」＋濁点を「が」と同じとみなすので、バイトの並びで比べる
    private let ids: [[UInt8]: Int]
    private let bytes: [UInt8: Int]
    private let scores: [Float]
    private let unknown: Int
    /// 前に空白を置かない文字
    private let tight: Set<Unicode.Scalar>

    init(file: GGUFFile) throws {
        guard let names = file.metadata["tokenizer.ggml.tokens"]?.stringArray, let types = file.metadata["tokenizer.ggml.token_type"]?.intArray,
              types.count == names.count
        else { throw GGUFError.missingMetadata("tokenizer.ggml.tokens") }
        scores = file.metadata["tokenizer.ggml.scores"]?.floatArray ?? Array(repeating: 0, count: names.count)
        unknown = file.int("tokenizer.ggml.unknown_token_id") ?? 0
        tight = Set((file.string("haas.tokenizer.no_space_before") ?? "").unicodeScalars)
        var pieces: [Piece] = [], ids: [[UInt8]: Int] = [:], bytes: [UInt8: Int] = [:]
        for (id, name) in names.enumerated() {
            switch types[id] {
            case 1:
                ids[Array(name.utf8)] = id
                pieces.append(.text(name.unicodeScalars.map { $0 == Self.mark ? " ".scalar : $0 }))
            case 6:
                // <0xE3> の形
                guard let byte = UInt8(name.dropFirst(3).prefix(2), radix: 16) else { throw GGUFError.invalid("tokenizer.ggml.tokens") }
                bytes[byte] = id
                pieces.append(.byte(byte))
            default:
                pieces.append(.control)
            }
        }
        self.pieces = pieces
        self.ids = ids
        self.bytes = bytes
        guard scores.count == names.count, pieces.indices.contains(unknown) else { throw GGUFError.invalid("tokenizer.ggml.scores") }
    }

    // MARK: 番号から文字へ

    func text(_ labels: [HaasDecoder.Label]) -> HaasText {
        var text = HaasText()
        var run: [UInt8] = [], start = 0, trust: Float = 1
        func finishRun() {
            for scalar in String(decoding: run, as: UTF8.self).unicodeScalars where scalar != "\u{FFFD}".scalar {
                text.append(scalar, at: start, trust: trust)
            }
            run = []
        }
        for label in labels where pieces.indices.contains(label.token) {
            switch pieces[label.token] {
            case .byte(let byte):
                (start, trust) = run.isEmpty ? (label.frame, label.trust) : (start, min(trust, label.trust))
                run.append(byte)
            case .text(let scalars):
                finishRun()
                for scalar in scalars { text.append(scalar, at: label.frame, trust: label.trust) }
            case .control:
                finishRun()
            }
        }
        finishRun()

        var result = HaasText()
        for (index, scalar) in text.scalars.enumerated() {
            if scalar.properties.isWhitespace {
                guard !result.scalars.isEmpty, index + 1 < text.scalars.count, !tight.contains(text.scalars[index + 1]) else { continue }
            }
            result.append(scalar, at: text.frames[index], trust: text.trusts[index])
        }
        while let last = result.scalars.last, last.properties.isWhitespace {
            result.scalars.removeLast()
            result.frames.removeLast()
            result.trusts.removeLast()
        }
        return result
    }

    // MARK: 言葉から番号へ

    /// 言葉を、モデルが書く時の番号の並びにする。
    /// 文の始まりでは言葉の始まりの印が付き、途中では付かないので、両方を返す。
    func forms(of word: String) -> [[Int]] {
        // モデルの正規化の表は、使う範囲では NFKC と同じ。Linux では半角カナの濁点が離れたまま残るので、もう一度くっつける。
        let text = word.precomposedStringWithCompatibilityMapping.precomposedStringWithCanonicalMapping.unicodeScalars
            .map { $0 == " ".scalar ? Self.mark : $0 }
        guard !text.isEmpty else { return [] }
        var parts = ([Self.mark] + text).map { Array(String($0).utf8) }
        while true {
            // いちばん点の高い隣どうし（同じ点なら左）をつなぐ
            var best: (index: Int, score: Float)?
            for index in parts.indices.dropLast() {
                guard let id = ids[parts[index] + parts[index + 1]] else { continue }
                if scores[id] > best?.score ?? -.infinity { best = (index, scores[id]) }
            }
            guard let best else { break }
            let right = parts.remove(at: best.index + 1)
            parts[best.index] += right
        }
        let whole = parts.flatMap(numbers)

        let mark = Array(String(Self.mark).utf8)
        let inside = Array(parts[0].dropFirst(mark.count))
        guard ids[parts[0]] != nil, parts[0].starts(with: mark) else { return [whole] }
        let rest = parts.dropFirst().flatMap(numbers)
        if inside.isEmpty { return rest.isEmpty ? [whole] : [rest, whole] }
        // 印とくっついていた文字は、印なしの同じ文字で書く
        var first: [Int] = []
        if let id = ids[inside] {
            first = [id]
        } else {
            for scalar in String(decoding: inside, as: UTF8.self).unicodeScalars {
                guard let id = ids[Array(String(scalar).utf8)] else { return [whole] }
                first.append(id)
            }
        }
        return [first + rest, whole]
    }

    private func numbers(_ part: [UInt8]) -> [Int] {
        if let id = ids[part] { return [id] }
        return part.map { bytes[$0] ?? unknown }
    }
}
