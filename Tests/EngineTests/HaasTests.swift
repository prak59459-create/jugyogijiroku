import Foundation
import Testing
@testable import MinutesCore

private let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures")

private func buffer(_ values: [Float]) -> HaasBuffer {
    let buffer = HaasBuffer(values.count)
    buffer.pointer.update(from: values, count: values.count)
    return buffer
}

/// すべての値の差が tolerance より小さいか
private func isClose(_ buffer: HaasBuffer, _ expected: [Float], _ tolerance: Float) -> Bool {
    expected.indices.allSatisfy { abs(buffer.pointer[$0] - expected[$0]) < tolerance }
}

private func text(_ string: String, start: Int = 0, step: Int = 1) -> HaasText {
    let scalars = Array(string.unicodeScalars)
    return HaasText(scalars: scalars, frames: scalars.indices.map { start + $0 * step })
}

/// Haas の形をした小さなモデル（重みは乱数）の計算が、公式のプログラムと同じになるか確かめる。
/// 正解は Tests/Fixtures/make_tiny_haas.py で作る。
struct TinyHaasTests {
    private struct Reference: Decodable {
        /// 16 ビットの音声
        var audio: Data
        /// 音の高さの分布（コマ × 高さ）
        var mel: Data
        /// 音量をそろえ、部屋の響きを弱めた時の分布。正解は Tests/Fixtures/make_haas_clean.py で作る。
        var clean: Data
        /// 1/8 に縮めた後（コマ × 幅）
        var subsampled: Data
        /// エンコーダーの結果（コマ × 幅）
        var projected: Data
        /// 声紋と、それを渡した時のエンコーダーの結果
        var voice: Data
        var followed: Data
        var tokens: [String: [Int]]
    }

    private let url = fixtures.appending(path: "tiny-haas.gguf")
    private let model: HaasModel
    private let config: HaasModel.Config
    private let samples: [Float]
    private let mel: [Float]
    private let clean: [Float]
    private let subsampled: [Float]
    private let projected: [Float]
    private let voice: [Float]
    private let followed: [Float]
    private let tokens: [String: [Int]]

    init() throws {
        model = try HaasModel(url: url)
        config = model.config
        let reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: fixtures.appending(path: "tiny-haas.json")))
        func floats(_ data: Data) -> [Float] { data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }
        samples = reference.audio.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
        mel = floats(reference.mel)
        clean = floats(reference.clean)
        // エンコーダーに入る前に √幅 を掛ける
        let scale = Float(model.config.width).squareRoot()
        subsampled = floats(reference.subsampled).map { $0 * scale }
        projected = floats(reference.projected)
        voice = floats(reference.voice)
        followed = floats(reference.followed)
        tokens = reference.tokens
    }

    /// 縮めた後の正解のうち、range の時刻の分（幅 × コマ）
    private func entered(_ range: Range<Int>) -> (values: HaasBuffer, frames: Int) {
        let rows = buffer(Array(subsampled[range.lowerBound * config.width..<range.upperBound * config.width]))
        let turned = HaasBuffer(range.count * config.width)
        HaasMath.transpose(rows.pointer, rows: range.count, columns: config.width, into: turned.pointer)
        return (turned, range.count)
    }

    private func encode(_ inputs: [(values: HaasBuffer, frames: Int)]) throws -> [HaasEncoder.Output] {
        try HaasEncoder(model: model)(inputs, checkpoint: { _ in })
    }

    @Test func readsSettings() {
        #expect(config.modes == ["verbatim", "intended"] && config.durations == [0, 1, 2, 3, 4] && config.valueSize == 4)
        #expect(config.samplesPerFrame == 1280 && config.secondsPerFrame == 0.08 && config.voiceSize == 12)
    }

    @Test func spectrogramMatches() throws {
        let spectrogram = try HaasSpectrogram(model: model)
        let result = try #require(spectrogram(samples[...], cleans: false))
        #expect(result.frames == 270 && mel.count == 270 * config.bins)
        #expect(isClose(result.values, mel, 0.0005))
        #expect(spectrogram(samples[..<300], cleans: false) == nil)
    }

    /// 音量をそろえ、響きを弱める。小さく録れた録音でも、同じ結果になる。
    @Test func cleansSound() throws {
        let spectrogram = try HaasSpectrogram(model: model)
        for loudness: Float in [1, 0.001, 30] {
            let result = try #require(spectrogram(samples.map { $0 * loudness }[...], cleans: true))
            #expect(result.frames == 270 && isClose(result.values, clean, 0.0005), "\(loudness)")
        }
        #expect(!isClose(buffer(mel), clean, 0.1))
        func isSame(_ samples: [Float], _ tolerance: Float) -> Bool {
            guard let new = spectrogram(samples[...], cleans: true), let old = spectrogram(samples[...], cleans: false) else { return false }
            return isClose(new.values, Array(UnsafeBufferPointer(start: old.values.pointer, count: old.frames * config.bins)), tolerance)
        }
        // 音が無い録音と、短すぎて響き方が分からない音
        #expect(isSame([Float](repeating: 0, count: 32000), 0.0001) && isSame(Array(samples[..<20000]), 0.5))
        // 声がほとんどなく、ほかの所の音を消してある録音
        let gated = samples.indices.map { $0 < 6400 ? samples[$0] : 0 }, result = try #require(spectrogram(gated[...], cleans: true))
        #expect((0..<result.frames * config.bins).allSatisfy { result.values.pointer[$0].isFinite && abs(result.values.pointer[$0]) < 20 })
    }

    /// 長い響きは弱まり、声そのものは残る
    @Test func weakensEcho() {
        // 強さが次々に変わる音に、だんだん弱くなる響きを重ねる
        let frames = 600, frequencies = 3
        var seed: UInt64 = 1
        func value() -> Float {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(seed >> 40) / Float(1 << 23) - 1
        }
        let dry = (0..<frames).map { frame in (0..<2 * frequencies).map { _ in value() * (frame / 20 % 3 == 0 ? 1 : 0.02) } }
        let spectrum = HaasBuffer(frames * 2 * frequencies)
        for frame in 0..<frames {
            for line in 0..<2 * frequencies {
                var sum = dry[frame][line]
                for back in 4..<30 where frame >= back { sum += dry[frame - back][line] * 0.5 * pow(0.85, Float(back)) }
                spectrum.pointer[frame * 2 * frequencies + line] = sum
            }
        }
        func distance() -> Float {
            var sum: Float = 0
            for frame in 0..<frames {
                for line in 0..<2 * frequencies { sum += pow(spectrum.pointer[frame * 2 * frequencies + line] - dry[frame][line], 2) }
            }
            return sum
        }
        let before = distance()
        HaasEcho.weaken(spectrum.pointer, frames: frames, frequencies: frequencies)
        #expect(distance() < before / 2)
    }

    @Test func subsamplingMatches() throws {
        let subsampling = try HaasSubsampling(model: model)
        let result = subsampling(HaasSpectrogram.Result(values: buffer(mel), frames: mel.count / config.bins))
        #expect(result.frames == 34 && subsampled.count == 34 * config.width)
        let turned = HaasBuffer(subsampled.count)
        HaasMath.transpose(result.values.pointer, rows: config.width, columns: result.frames, into: turned.pointer)
        #expect(isClose(turned, subsampled, 0.0001))
    }

    @Test func encoderMatches() throws {
        let result = try #require(try encode([entered(0..<34)]).first)
        #expect(result.frames == 34 && projected.count == 34 * config.jointWidth)
        #expect(isClose(result.values, projected, 0.0005))
    }

    /// 長さの違う音声をまとめて計算しても、1 つずつ計算した時と同じになる
    @Test func encodesTogether() throws {
        let ranges = [3..<20, 0..<34, 5..<6, 10..<34, 0..<34]
        let together = try encode(ranges.map(entered))
        for (range, result) in zip(ranges, together) {
            let alone = try #require(try encode([entered(range)]).first)
            let values = Array(UnsafeBufferPointer(start: alone.values.pointer, count: range.count * config.jointWidth))
            #expect(isClose(result.values, values, 0.0005), "\(range)")
        }
        #expect(isClose(together[1].values, projected, 0.0005))
    }

    /// 声紋を渡して、1 人の声だけを追う
    @Test func followsVoice() throws {
        let encoder = try HaasEncoder(model: model), inputs = [entered(0..<34), entered(0..<20)]
        encoder.follow(voice, in: inputs)
        let outputs = try encoder(inputs, checkpoint: { _ in })
        #expect(isClose(outputs[0].values, followed, 0.0005) && !isClose(outputs[0].values, projected, 0.0005))
        #expect(try HaasDecoder(model: model).decode(outputs[0], mode: 0).map(\.token) == tokens["voice"])
        #expect(tokens["voice"] != tokens["verbatim"])
    }

    @Test func decoderMatches() throws {
        let decoder = try HaasDecoder(model: model)
        let input = HaasEncoder.Output(values: buffer(projected), frames: projected.count / config.jointWidth)
        for (index, mode) in config.modes.enumerated() {
            #expect(decoder.decode(input, mode: index).map(\.token) == tokens[mode], "\(mode)")
        }
    }

    @Test func wholeProcedureMatches() throws {
        let result = try #require(try HaasSpectrogram(model: model)(samples[...], cleans: false))
        let output = try #require(try encode([try HaasSubsampling(model: model)(result)]).first)
        let labels = try HaasDecoder(model: model).decode(output, mode: 0)
        #expect(labels.map(\.token) == tokens["verbatim"])
        #expect(labels.allSatisfy { (0..<output.frames).contains($0.frame) } && zip(labels, labels.dropFirst()).allSatisfy { $0.frame <= $1.frame })
        #expect(labels.allSatisfy { $0.trust > 0 && $0.trust <= 1 } && Set(labels.map(\.trust)).count > 1)
    }

    /// 音声を少しずつ渡しても、まとめて渡しても同じ結果になる
    @Test func readsInAnyAmount() throws {
        let transcriber = try HaasTranscriber(url: url)
        let long = (0..<30).flatMap { index in samples.map { $0 * (index % 4 == 3 ? 0.001 : 1) } }
        var results: [[HaasTranscriber.Piece]] = []
        for amount in [long.count, 4001] {
            var place = 0, progress: [Double] = [], shown: [HaasTranscriber.Piece] = []
            results.append(try transcriber.transcribe(.init(words: [.init(written: "語", readings: ["ab"])])) {
                guard place < long.count else { return nil }
                defer { place += amount }
                return Array(long[place..<min(place + amount, long.count)])
            } checkpoint: {
                progress.append($0)
                shown += $1
            })
            #expect(progress == progress.sorted() && progress.last == Double(long.count) / 16000)
            // 途中で渡した文は、最後の結果と同じになる
            #expect(shown == results.last?.dropLast())
        }
        #expect(results[0] == results[1] && !results[0].isEmpty)
        #expect(zip(results[0], results[0].dropFirst()).allSatisfy { $0.start <= $1.start } && results[0].allSatisfy { $0.start < $0.end })
    }

    /// 途中で止まっても、書いておいた所から続ければ、通して聞いた時と同じになる
    @Test func continuesHalfway() throws {
        let transcriber = try HaasTranscriber(url: url)
        let long = (0..<30).flatMap { index in samples.map { $0 * (index % 4 == 3 ? 0.001 : 1) } }
        func hear(from start: HaasTranscriber.Progress, save: (HaasTranscriber.Progress) -> Void) throws -> [HaasTranscriber.Piece] {
            var rest: [Float]? = Array(long[start.next...]), shown: [HaasTranscriber.Piece] = []
            let pieces = try transcriber.transcribe(.init(group: 1), from: start) {
                defer { rest = nil }
                return rest
            } save: {
                save($0)
            } checkpoint: {
                shown += $1
            }
            #expect(shown == pieces.dropLast())
            return pieces
        }
        var saved: [HaasTranscriber.Progress] = []
        let whole = try hear(from: .init()) { saved.append($0) }
        #expect(saved.count > 2 && saved.last?.next == long.count)
        for progress in saved {
            let copy = try JSONDecoder().decode(HaasTranscriber.Progress.self, from: JSONEncoder().encode(progress))
            #expect(try hear(from: copy) { _ in } == whole)
        }
    }

    /// 決めた所だけをもう 1 度聞き、途中で止まっても、続きから同じ結果になる
    @Test func listensAgain() throws {
        let transcriber = try HaasTranscriber(url: url)
        let long = (0..<30).flatMap { index in samples.map { $0 * (index % 4 == 3 ? 0.001 : 1) } }
        var rest: [Float]? = long, heard = HaasTranscriber.Progress()
        _ = try transcriber.transcribe(read: {
            defer { rest = nil }
            return rest
        }, save: { heard = $0 }, checkpoint: { _, _ in })

        func again(_ parts: [HaasTranscriber.Part], from start: HaasTranscriber.Progress, _ save: (HaasTranscriber.Progress) -> Void = { _ in })
            throws -> (progress: HaasTranscriber.Progress, read: [Range<Int>]) {
            var read: [Range<Int>] = []
            let progress = try transcriber.hearAgain(parts, following: voice, .init(group: 1), from: start) { range in
                read.append(range)
                return Array(long[range.clamped(to: 0..<long.count)])
            } save: {
                save($0)
            } checkpoint: { ratio in
                #expect((0...1.0001).contains(ratio))
            }
            return (progress, read)
        }
        // 短い所は聞き直さない
        let nothing = try again([.init(span: 1..<1.5)], from: heard)
        #expect(nothing.progress == heard && nothing.read.isEmpty)
        // 声を追う所と、追わない所があってもよい
        let parts: [HaasTranscriber.Part] = [.init(span: 2..<18, isFollowed: true), .init(span: 19..<40)]
        var saved: [HaasTranscriber.Progress] = []
        let whole = try again(parts, from: heard) { saved.append($0) }
        #expect(!whole.read.isEmpty && whole.read.allSatisfy { $0.lowerBound % 1280 == 0 && $0.upperBound % 1280 == 0 })
        func isInside(_ range: Range<Int>) -> Bool {
            parts.contains { part in
                let start = Int(part.span.lowerBound * 16000) - 1280, end = Int(part.span.upperBound * 16000) + 1280
                return start <= range.lowerBound && range.upperBound <= end
            }
        }
        #expect(whole.read.allSatisfy { isInside($0) })
        #expect(zip(whole.read, whole.read.dropFirst()).allSatisfy { $0.upperBound <= $1.lowerBound })
        #expect(saved.count == whole.read.count && saved.last == whole.progress)
        // ほかの所の文は変わらない
        let last = Int(40 / 0.08) + 1
        func tail(_ text: HaasText) -> HaasText { HaasText(scalars: [], frames: text.frames.filter { $0 > last }) }
        #expect(tail(whole.progress.text) == tail(heard.text) && whole.progress.text.frames == whole.progress.text.frames.sorted())
        // 声を追わない時と、声紋を渡さない時は同じ
        let plain = try again(parts.map { .init(span: $0.span) }, from: heard)
        let without = try transcriber.hearAgain(parts, .init(group: 1), from: heard, read: { Array(long[$0.clamped(to: 0..<long.count)]) }, checkpoint: { _ in })
        #expect(plain.progress == without)
        // もう聞いた所は飛ばす
        for progress in saved {
            let copy = try JSONDecoder().decode(HaasTranscriber.Progress.self, from: JSONEncoder().encode(progress))
            let continued = try again(parts, from: copy), done = progress.again ?? 0
            #expect(continued.read == whole.read.filter { $0.lowerBound >= done })
            #expect(continued.progress.text.scalars == whole.progress.text.scalars && continued.progress.full.scalars == whole.progress.full.scalars)
        }
    }

    @Test func stopsHalfway() throws {
        let transcriber = try HaasTranscriber(url: url)
        var parts: [[Float]] = [samples]
        #expect(throws: CancellationError.self) {
            try transcriber.transcribe(read: { parts.popLast() }, checkpoint: { seconds, _ in if seconds > 1 { throw CancellationError() } })
        }
        #expect(try transcriber.transcribe(read: { nil }, checkpoint: { _, _ in }).isEmpty)
        #expect(throws: GGUFError.self) { try HaasTranscriber(url: fixtures.appending(path: "tiny-lfm3.gguf")) }
    }
}

/// 区切る所と、文に分ける所
struct HaasSplitTests {
    @Test func cutsAtLongestPause() {
        var strengths = [Float](repeating: 1, count: 2400)
        for index in 1000..<1030 { strengths[index] = 0.001 }
        for index in 1500..<1590 { strengths[index] = 0.002 }
        for index in 100..<400 { strengths[index] = 0.001 }
        #expect((1540...1550).contains(HaasTranscriber.longestPause(strengths, from: 800)))
        // 短い弱まりしかなければ、いちばん弱い所
        strengths = (0..<2400).map { $0 % 100 < 10 ? 0.01 : 1 }
        for index in 2000..<2010 { strengths[index] = 0.001 }
        #expect(HaasTranscriber.longestPause(strengths, from: 800) == 2005)
        // 音が無い録音
        #expect((800...2400).contains(HaasTranscriber.longestPause([Float](repeating: 0, count: 2400), from: 800)))
    }

    /// もう 1 度聞く時は、初めに区切った所では必ず、文の切れ目では長くなりそうな時だけ分ける
    @Test func dividesLongParts() {
        func divide(_ range: Range<Int>, _ breaks: [Int]) -> [Range<Int>] { HaasTranscriber.divide(range, at: breaks, length: 125) }
        #expect(divide(0..<100, [50]) == [0..<100])
        #expect(divide(0..<300, [20, 60, 110, 170, 200, 290]) == [0..<110, 110..<200, 200..<300])
        // 短すぎる所はできないようにする
        #expect(divide(0..<300, [25]) == [0..<300] && divide(0..<300, [26]) == [0..<26, 26..<300] && divide(0..<300, []) == [0..<300])
        #expect(divide(10..<400, [5, 60, 100, 150, 260, 500]) == [10..<100, 100..<150, 150..<260, 260..<400])
    }

    private func split(_ parts: HaasText...) -> [HaasTranscriber.Piece] {
        var whole = HaasText()
        for part in parts { whole.join(part) }
        return HaasTranscriber.split(whole, secondsPerFrame: 0.08)
    }

    @Test func splitsIntoSentences() {
        let pieces = split(text("光は直進します。鏡では反射します！？", step: 2), text("では、", start: 100), text("次です", start: 140))
        #expect(pieces.map(\.text) == ["光は直進します。", "鏡では反射します！？", "では、", "次です"])
        #expect(pieces[0].start == 0 && abs(pieces[0].end - 13 * 0.08) < 0.001 && abs(pieces[1].start - 16 * 0.08) < 0.001)
        #expect(abs(pieces[3].start - 11.2) < 0.001)
        // 長い文は読点で分け、記号だけの所は捨てる
        let long = String(repeating: "あ", count: 85) + "、" + String(repeating: "い", count: 5) + "、うえ"
        #expect(split(text(long)).map(\.text.count) == [86, 8])
        #expect(split(text("、。")).isEmpty && split(text("")).isEmpty)
        // 英語の途中で区切れた時だけ、間に空白を入れる
        #expect(split(text("We use"), text("light", start: 7)).map(\.text) == ["We use light"])
        #expect(split(text("光と"), text("light", start: 3)).map(\.text) == ["光とlight"])
    }

    /// 「えー」などを省いた文と一緒に、省かなかった文も作る
    @Test func keepsWhatWasOmitted() {
        #expect(text("光は直進します").restoring(text("えー光はあのー直進しますね")).string == "えー光はあのー直進しますね")
        // 省いた所のほかは、書き方が違っても、元の文のまま
        #expect(text("光は直進します").restoring(text("えー光が直新します")).string == "えー光は直進します")
        let all = text("えー光は直進します。あの鏡です。えーと"), short = HaasText(
            scalars: Array("光は直進します。鏡です。".unicodeScalars), frames: Array(2...9) + Array(12...15))
        let pieces = HaasTranscriber.split(short, full: all, secondsPerFrame: 0.08)
        #expect(pieces.map(\.text) == ["光は直進します。", "鏡です。"] && pieces.map(\.full) == ["えー光は直進します。", "あの鏡です。えーと"])
        #expect(HaasTranscriber.split(short, full: short, secondsPerFrame: 0.08).allSatisfy { $0.full == nil })
    }

    /// 聞き直した所の文だけを入れ替える
    @Test func replacesPart() throws {
        var heard = text("光は直進します。We use light。鏡です。")
        let start = try #require(heard.string.unicodeScalars.firstIndex(of: "W")).utf16Offset(in: heard.string)
        #expect(start == 8 && heard.places(8..<20) == 8..<21)
        // 文の終わりの印は残す
        heard.replace(heard.places(8..<20), with: text("レンズです", start: 9))
        #expect(heard.string == "光は直進します。レンズです。鏡です。" && heard.frames == heard.frames.sorted())
        // 句読点は、次の声が始まってから書かれることがある
        var late = text("はい。では", step: 1)
        late.frames = [0, 1, 6, 6, 7]
        #expect(late.places(0..<6) == 0..<3 && late.places(6..<9) == 3..<5 && late.places(9..<20) == 5..<5)
        // 英語の単語の間の空白は残す
        var english = text("We use light")
        english.replace(english.places(2..<6), with: text("see", start: 3))
        #expect(english.string == "We see light")

        heard = text("光です")
        heard.trusts = [1, 0.5, 0.25]
        #expect(abs(heard.confidence(0..<3) - log(0.125) / 3) < 0.0001 && heard.confidence(1..<1) == -.infinity)
        let copy = try JSONDecoder().decode(HaasText.self, from: JSONEncoder().encode(heard))
        #expect(copy == heard)
        // 前の版で書いたもの
        let old = try JSONDecoder().decode(HaasText.self, from: Data(#"{"text":"光","frames":[3],"trusts":[50]}"#.utf8))
        #expect(old == HaasText(scalars: ["光".scalar], frames: [3], trusts: [0.5]))
    }

    /// 聞き直した文が、前より自信がないか、短くなった時は使わない
    @Test func choosesBetterText() {
        var old = text("光は直進します。")
        old.trusts = Array(repeating: 0.9, count: 8)
        func isBetter(_ string: String, _ trust: Float) -> Bool {
            var new = text(string)
            new.trusts = Array(repeating: trust, count: new.scalars.count)
            return HaasTranscriber.isBetter(new, than: old, 0..<8)
        }
        #expect(isBetter("光は直進する", 0.95) && isBetter("光は直進する", 0.87))
        #expect(!isBetter("光は直進する", 0.8) && !isBetter("光は。。。。", 1) && !isBetter("", 1))
        #expect(!HaasTranscriber.isBetter(text("光"), than: old, 3..<3))
    }

    /// 自信がない文字を含む言葉を、言葉ごと選ぶ
    @Test func findsDoubtfulWords() {
        var heard = text("入射角と反射角は、レンズで等しい。We use light。")
        for (index, scalar) in heard.scalars.enumerated() where "射と等しu".unicodeScalars.contains(scalar) && index > 3 { heard.trusts[index] = 0.3 }
        let pieces = HaasTranscriber.split(heard, secondsPerFrame: 0.08)
        #expect(pieces.map(\.doubts) == [["反射角", "等"], ["use"]])
    }
}

/// 用語の扱いが、公式のプログラムと同じになるか確かめる。正解は Tests/Fixtures/make_haas_words.py で作る。
struct HaasWordTests {
    struct Reference: Decodable {
        struct Case: Decodable {
            struct Walk: Decodable {
                var path: [Int]
                var shown: [Int]
                var scores: [[Float]]
            }

            /// 「用語=読み,読み」の形
            var words: [String]
            var strength: Float
            var spellings: [String]
            var format: [[String]]
            var merge: [[String]]
            var walk: [Walk]

            func vocabulary() throws -> HaasVocabulary {
                try #require(HaasVocabulary(words.map { word in
                    let parts = word.split(separator: "=").map(String.init)
                    return .init(written: parts[0], readings: parts.count > 1 ? parts[1].split(separator: ",").map(String.init) : [])
                }))
            }
        }

        var cases: [Case]
        var forms: [String: [[Int]]]

        static func load() throws -> Reference {
            try JSONDecoder().decode(Reference.self, from: Data(contentsOf: fixtures.appending(path: "haas-words.json")))
        }
    }

    @Test func handlesWordsLikeOfficialProgram() throws {
        for item in try Reference.load().cases {
            let vocabulary = try item.vocabulary()
            #expect(vocabulary.strength == item.strength && vocabulary.spellings == item.spellings)
            for pair in item.format { #expect(vocabulary.format(text(pair[0])).string == pair[1], "\(pair)") }
            for three in item.merge {
                #expect(vocabulary.merge(plain: text(three[0]), boosted: text(three[1])).string == three[2], "\(three)")
            }
        }
        #expect(HaasVocabulary([.init(written: " ")]) == nil)
    }

    /// 書き方を直しても、時刻は元の場所のまま
    @Test func keepsTimes() throws {
        let vocabulary = try #require(HaasVocabulary([.init(written: "屈折", readings: ["くっせつ"])]))
        let result = vocabulary.format(text("光のくっせつです", step: 3))
        #expect(result.string == "光の屈折です" && result.frames == [0, 3, 6, 6, 18, 21])
    }
}

/// 本物のモデルが、公式のプログラムと同じ文字を書くか確かめる（HAAS_GGUF にファイルの場所を入れた時だけ）
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["HAAS_GGUF"] != nil))
struct RealHaasTests {
    private let source = URL(filePath: ProcessInfo.processInfo.environment["HAAS_GGUF"] ?? "")

    @Test func numbersWordsLikeOfficialProgram() throws {
        let file = try GGUFFile.open(source), tokenizer = try HaasTokenizer(file: file)
        let reference = try HaasWordTests.Reference.load()
        for (word, forms) in reference.forms { #expect(tokenizer.forms(of: word) == forms, "\(word)") }
        for item in reference.cases {
            let vocabulary = try item.vocabulary()
            let tree = HaasWordTree(vocabulary.spellings.flatMap(tokenizer.forms), strength: vocabulary.strength, vocabulary: 3072)
            for walk in item.walk {
                var position = HaasWordTree.root
                for (token, scores) in zip(walk.path, walk.scores) {
                    position = tree.next(position, token)
                    let bonus = tree.bonus(position)
                    #expect(zip(walk.shown, scores).allSatisfy { abs(bonus.pointer[$0] - $1) < 0.0001 }, "\(walk.path) \(token)")
                }
            }
        }
    }

    /// 1 秒ずつ間をあけた 5 つの文。2 番目と 4 番目、1 番目と 5 番目は同じ録音。
    /// 音を直してから聞く時は、1/1000 の大きさで録れていても、同じように聞き取れる。直さないと、2 番目と 4 番目を聞き落とす。
    @Test(.timeLimit(.minutes(20)), arguments: [false, true]) func hearsLikeOfficialProgram(cleans: Bool) throws {
        let clips = try [1, 2, 3, 2, 1].map { number in
            // 16 ビット、16kHz、モノラルの WAV。先頭の 44 バイトは見出し。
            let data = Data(try Data(contentsOf: fixtures.appending(path: "speech-\(number).wav")).dropFirst(44))
            return data.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 * (cleans ? 0.001 : 1) } }
        }
        var waiting = clips.flatMap { [$0, [Float](repeating: 0, count: 16000)] }
        waiting.removeLast()
        let length = Double(waiting.reduce(0) { $0 + $1.count }) / 16000
        let transcriber = try HaasTranscriber(url: source)
        var pieces: [HaasTranscriber.Piece] = []
        let time = try ContinuousClock().measure {
            pieces = try transcriber.transcribe(.init(words: [.init(written: "CEP", readings: ["シーイーピー"])], cleans: cleans)) {
                waiting.isEmpty ? nil : waiting.removeFirst()
            } checkpoint: { _, _ in }
        }
        print("文字起こし: \(length) 秒の録音に \(time)", pieces)
        #expect(pieces.map(\.text) == [
            "マルテリーにとっては、四年間で五度目のCEPです。", "今シーズン最初の発病例が報告されたのは7月下旬でした。",
            "宇宙にある人工衛星は通話を受信して、ほぼ瞬時にそれを反映します。", "今シーズン最初の発病例が報告されたのは7月下旬でした。",
            "マルテリーにとっては、4年間で\(cleans ? "5" : "五")度目のCEPです。",
        ])
        // 録音の頭からの、声の始まりの時刻
        for (piece, start) in zip(pieces, [2.24, 10.8, 19.84, 28.4, 37.52]) { #expect(abs(piece.start - start) < 0.3, "\(piece)") }
    }
}
