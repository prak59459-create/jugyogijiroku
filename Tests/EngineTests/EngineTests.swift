import Foundation
import Testing
@testable import MinutesEngine

private let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures")

/// 使い終わったら消えるファイル
private final class TemporaryFile {
    let url = FileManager.default.temporaryDirectory.appending(path: "engine-\(UUID().uuidString).llw")
    deinit { try? FileManager.default.removeItem(at: url) }
}

/// LFM3 の形をした小さなモデル（重みは乱数）の計算が、llama.cpp と同じになるか確かめる。
/// 正解は Tests/Fixtures/make_tiny_lfm3.py で作る。
@Suite(.serialized) struct TinyModelTests {
    private struct Reference: Decodable {
        var tokens: [Int]
        var vocab: Int
        var positions: [Int]
        /// positions の位置ごとの、次の単語の点数（Float32）
        var logits: Data
    }

    private let reference: Reference
    private let expected: [[Float]]

    init() throws {
        reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: fixtures.appending(path: "tiny-lfm3.json")))
        let flat = reference.logits.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let vocab = reference.vocab
        expected = reference.positions.indices.map { Array(flat[$0 * vocab..<($0 + 1) * vocab]) }
    }

    private func convert(compact: Bool, groups: GGUFMatrix.Storage? = nil) throws -> (GGUFWeightStore, TemporaryFile) {
        let file = TemporaryFile()
        try GGUFConverter.convert(gguf: fixtures.appending(path: "tiny-lfm3.gguf"), to: file.url, compact: compact, groups: groups)
        return (try GGUFWeightStore(url: file.url), file)
    }

    private func largestDifference(_ a: [Float], _ b: [Float]) -> Float {
        a.count == b.count ? zip(a, b).map { abs($0 - $1) }.max() ?? .infinity : .infinity
    }

    /// 正解のある位置まで順に読ませて、点数を比べる
    private func check(_ model: any GGUFEvaluator, batch: Int, tolerance: Float) throws {
        for (position, logits) in zip(reference.positions, expected) {
            let result = try model.evaluate(Array(reference.tokens[model.length...position]), batch: batch, progress: nil)
            let difference = largestDifference(result, logits)
            #expect(difference < tolerance, "位置 \(position)・\(batch) 個ずつ: ずれ \(difference)")
        }
    }

    /// 少しだけ戻る時は残っている記録から、大きく戻る時は最初から読み直して、同じ答えになる
    private func checkRewinding(_ model: any GGUFEvaluator, tolerance: Float) throws {
        let last = try #require(expected.last), tokens = reference.tokens
        _ = try model.evaluate(Array(tokens[model.length...]))
        model.truncate(to: 280)
        #expect(model.length == 280)
        #expect(largestDifference(try model.evaluate(Array(tokens[280...])), last) < tolerance)
        model.truncate(to: 30)
        #expect(model.length == 30)
        let index = try #require(reference.positions.firstIndex(of: 40))
        #expect(largestDifference(try model.evaluate(Array(tokens[30...40])), expected[index]) < tolerance)
        #expect(largestDifference(try model.evaluate(Array(tokens[41...])), last) < tolerance)
        model.truncate(to: 0)
        try check(model, batch: 64, tolerance: tolerance)
    }

    @Test func readsStructure() throws {
        let (store, _) = try convert(compact: true)
        let config = store.config
        #expect(config.layers.map(\.convolution) == [true, true, false, true, false, true])
        #expect(config.layers.map(\.sliding) == [false, false, false, false, true, false])
        #expect(config.slidingWindow == 16 && config.convolutionLength == 7)
        #expect(config.hasPostNorms && config.hasQKNorm && config.ropePairsAreSplit && !config.ropeFactorsOnSlidingLayers)
        #expect(config.ropeBase == 1_000_000 && config.slidingRopeBase == 10_000)
        // 位置ごとに増えるのは、注意の 2 つの層の分だけ
        #expect(config.kvBytesPerToken == 2 * 8 * 2 * 4)
    }

    @Test(arguments: [1, 5, 64]) func matchesLlama(batch: Int) throws {
        let (store, file) = try convert(compact: false)
        defer { withExtendedLifetime(file) {} }
        try check(try GGUFModel(store: store, maxContext: 512), batch: batch, tolerance: 0.0005)
    }

    @Test func rewinds() throws {
        let (store, file) = try convert(compact: false)
        defer { withExtendedLifetime(file) {} }
        try checkRewinding(try GGUFModel(store: store, maxContext: 512), tolerance: 0.0005)
    }

    #if canImport(Metal)
    @Test func matchesLlamaOnGPU() throws {
        let (store, file) = try convert(compact: false)
        defer { withExtendedLifetime(file) {} }
        // 正解と同じ Float の KV キャッシュで比べる
        GGUFMetalModel.halfPrecisionCache = false
        defer { GGUFMetalModel.halfPrecisionCache = true }
        for batch in [1, 5, 64] { try check(try GGUFMetalModel(store: store, maxContext: 512), batch: batch, tolerance: 0.005) }
        try checkRewinding(try GGUFMetalModel(store: store, maxContext: 512), tolerance: 0.005)
    }

    /// 本物のモデルと同じ 4 ビットの重みと半精度の KV キャッシュで、GPU と CPU が同じになる
    @Test func matchesCPUOnGPU() throws {
        let (store, file) = try convert(compact: true, groups: .q4Groups)
        defer { withExtendedLifetime(file) {} }
        let gpu = try GGUFMetalModel(store: store, maxContext: 512), cpu = try GGUFModel(store: store, maxContext: 512)
        for count in [1, 7, 48, 1, 100, 1, 1, 141] {
            let tokens = Array(reference.tokens[cpu.length..<cpu.length + count])
            let difference = GGUFModelFactory.relativeDifference(try gpu.evaluate(tokens), try cpu.evaluate(tokens))
            #expect(difference < 0.01, "位置 \(cpu.length): ずれ \(difference)")
        }
    }
    #endif

    /// 標準のモデルの形式 (Q4_0) を変えても、重みの値は変わらない
    @Test func keepsQ4Weights() throws {
        // 倍率は、普通の値・負・0・とても小さい値
        let scales: [Float] = [0.0123, -0.5, 0, 6e-6, -3e-5, 1.75, 0.0009, -1.0e-3]
        var source: [UInt8] = []
        for (block, scale) in scales.enumerated() {
            let bits = Half.fromFloat(scale)
            source += [UInt8(bits & 0xFF), UInt8(bits >> 8)]
            source += (0..<16).map { UInt8(truncatingIfNeeded: $0 * 37 + block * 91 + 5) }
        }
        let columns = scales.count * 32
        var expected = [Float](repeating: 0, count: columns)
        var values = [Float](repeating: 0, count: columns)
        // 8 バイトずつ書くので、置き場所を 8 の倍数にそろえる
        var nibbles = [UInt64](repeating: 0, count: columns / 16)
        var params = [UInt16](repeating: 0, count: scales.count * 2)
        try source.withUnsafeBytes { source in
            try GGUFQuant.dequantize(.q4_0, source: source.baseAddress!, count: columns, into: &expected)
            try nibbles.withUnsafeMutableBytes { nibbles in
                try params.withUnsafeMutableBufferPointer { params in
                    let target = GGUFGroupQuant.RowTarget(
                        nibbles: nibbles.baseAddress!.assumingMemoryBound(to: UInt8.self), high: nil, params: params.baseAddress!)
                    try GGUFGroupQuant.packRow(
                        type: .q4_0, source: source.baseAddress!, columns: columns, bits: 4, into: target, scratch: .init(columns: columns))
                    for column in 0..<columns {
                        let byte = target.nibbles[column / 2]
                        let q = column % 2 == 0 ? byte & 15 : byte >> 4
                        let scale = GGUFQuant.half(target.params[column / 32 * 2])
                        let minimum = GGUFQuant.half(target.params[column / 32 * 2 + 1])
                        values[column] = Float(q) * scale + minimum
                    }
                }
            }
        }
        #expect(values == expected)
    }

    @Test func tokenizes() throws {
        let files = try GGUFTokenizer.files(from: try GGUFFile.open(fixtures.appending(path: "tiny-lfm3.gguf")))
        let tokenizer = try HFTokenizer(tokenizerJSON: files.tokenizerJSON, tokenizerConfigJSON: files.tokenizerConfigJSON)
        let tokens = tokenizer.encode("<|im_start|>abc a光<|im_end|>", addSpecialTokens: true)
        // 「abc」「 a」は 1 つにまとまり、「光」は 3 バイト
        #expect(tokens.count == 7)
        #expect(tokens.first == tokenizer.tokenID(for: "<|im_start|>") && tokens.last == tokenizer.tokenID(for: "<|im_end|>"))
        #expect(tokenizer.decode(tokens, skipSpecialTokens: true) == "abc a光")
        #expect(tokenizer.eosToken == "<|im_end|>")
    }
}

/// 本物のモデル。環境変数にモデルの場所がある時だけ試す。
struct RealModel: Sendable, CustomTestStringConvertible {
    var name: String
    /// 正解。Tests/Fixtures/make_reference.py で作る。
    var reference: String
    var file: String?
    /// 単語の表がある、ファイルの初めの部分
    var head: String?
    /// 計算に使う形に変えてから読む
    var isConverted: Bool

    var testDescription: String { name }

    private static let environment = ProcessInfo.processInfo.environment
    static let all = [
        RealModel(name: "Ternary Bonsai 2 9B", reference: "bonsai.json", file: environment["BONSAI_GGUF"],
                  head: environment["BONSAI_HEAD"] ?? environment["BONSAI_GGUF"], isConverted: false),
        RealModel(name: "LFM3-1.7B", reference: "lfm3.json", file: environment["MINUTES_GGUF"], head: environment["MINUTES_GGUF"], isConverted: true),
    ]
}

/// 議事録を書くモデルを、llama.cpp と比べる
@Suite(.serialized, .enabled(if: RealModel.all.contains { $0.head != nil })) struct RealModelTests {
    private struct Reference: Decodable {
        struct Text: Decodable {
            var text: String
            var tokens: [Int]
        }

        var texts: [Text]
        var prompt: String
        var promptTokens: [Int]
        /// いちばん点数の高い単語を選び続けた時の続き
        var next: [Int]

        init(_ model: RealModel) throws {
            self = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: fixtures.appending(path: model.reference)))
        }
    }

    @Test(arguments: RealModel.all.filter { $0.head != nil }) func tokenizesLikeLlama(model: RealModel) throws {
        let reference = try Reference(model), files = try GGUFTokenizer.files(from: try GGUFFile.open(URL(filePath: model.head ?? "")))
        let tokenizer = try HFTokenizer(tokenizerJSON: files.tokenizerJSON, tokenizerConfigJSON: files.tokenizerConfigJSON)
        for text in reference.texts + [.init(text: reference.prompt, tokens: reference.promptTokens)] {
            #expect(tokenizer.encode(text.text, addSpecialTokens: false) == text.tokens, "\(text.text)")
            #expect(tokenizer.decode(text.tokens, skipSpecialTokens: false) == text.text)
        }
    }

    @Test(.timeLimit(.minutes(20)), arguments: RealModel.all.filter { $0.file != nil }) func continuesLikeLlama(model: RealModel) throws {
        let reference = try Reference(model), source = URL(filePath: model.file ?? "")
        let file = TemporaryFile(), clock = ContinuousClock()
        if model.isConverted { print("変換:", try clock.measure { try GGUFConverter.convert(gguf: source, to: file.url) }) }
        let made = try GGUFModelFactory.make(store: model.isConverted ? file.url : source, context: 512, useGPU: true)
        print(made.model.computeDescription, made.note ?? "")
        #if canImport(Metal)
        #expect(made.isMetal, "GPU で計算できない: \(made.note ?? "")")
        #endif
        var logits: [Float] = []
        print("読む:", try clock.measure { logits = try made.model.evaluate(reference.promptTokens) })
        var written: [Int] = []
        print("書く:", try clock.measure {
            for _ in reference.next {
                written.append(LogitsMath.argmax(logits)?.index ?? -1)
                logits = try made.model.evaluate([written[written.count - 1]])
            }
        })
        #expect(written == reference.next)
        withExtendedLifetime(file) {}
    }
}
