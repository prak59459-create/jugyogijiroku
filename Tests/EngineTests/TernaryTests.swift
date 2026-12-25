import Foundation
#if canImport(Metal)
import Metal
#endif
import Testing
@testable import MinutesEngine

private let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Fixtures")

/// 使い終わったら消えるファイル
private final class TemporaryFile {
    let url = FileManager.default.temporaryDirectory.appending(path: "ternary-\(UUID().uuidString).gguf")
    deinit { try? FileManager.default.removeItem(at: url) }
}

/// 出力層が別のもの（9B と同じ）と、埋め込みの表と共通のもの（4B と同じ）
private let modelNames = ["tiny-bonsai", "tiny-bonsai-tied"]

private func largestDifference(_ a: [Float], _ b: [Float]) -> Float {
    a.count == b.count ? zip(a, b).map { abs($0 - $1) }.max() ?? .infinity : .infinity
}

#if canImport(Metal)
/// 3 つの値だけの重みは、Apple シリコンの GPU だけで計算する。
/// GitHub の Mac の仮想の GPU は、種類（.apple7）を答えないが、同じ計算ができるので、CPU の種類で見分ける。
let hasAppleGPU: Bool = {
    #if arch(arm64)
    return MTLCreateSystemDefaultDevice() != nil
    #else
    return false
    #endif
}()
#endif

/// Ternary Bonsai 2 の形をした小さなモデル（3 つの値だけの重みを回転したまま置いたもの）の計算が、llama.cpp と同じになるか確かめる。
/// 正解は Tests/Fixtures/make_tiny_bonsai.py で作る。
@Suite(.serialized) struct TernaryModelTests {
    private struct Reference: Decodable {
        var tokens: [Int]
        var vocab: Int
        var positions: [Int]
        /// positions の位置ごとの、次の単語の点数（Float32）
        var logits: Data

        var expected: [[Float]] {
            let flat = logits.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            return positions.indices.map { Array(flat[$0 * vocab..<($0 + 1) * vocab]) }
        }
    }

    /// 点数は -20〜20 くらい。CPU の種類によって足す順番が違うので、ずれ方も少し変わる。
    private static let cpuTolerance: Float = 0.003

    private func file(_ name: String) -> URL { fixtures.appending(path: name + ".gguf") }

    private func readReference(_ name: String) throws -> Reference {
        try JSONDecoder().decode(Reference.self, from: Data(contentsOf: fixtures.appending(path: name + ".json")))
    }

    /// 正解のある位置まで順に読ませて、点数を比べる
    private func check(_ model: any GGUFEvaluator, _ reference: Reference, batch: Int, tolerance: Float) throws {
        for (position, logits) in zip(reference.positions, reference.expected) {
            let result = try model.evaluate(Array(reference.tokens[model.length...position]), batch: batch, progress: nil)
            let difference = largestDifference(result, logits)
            #expect(difference < tolerance, "位置 \(position)・\(batch) 個ずつ: ずれ \(difference)")
        }
    }

    @Test func readsStructure() throws {
        let store = try GGUFWeightStore(url: file("tiny-bonsai"))
        let config = store.config
        #expect(config.layers.map(\.deltaNet) == [true, false] && config.attentionOutputGate && !config.tiedOutput)
        #expect(config.rotation?.blockSize == 256 && config.rotation?.groupsValueHeads == true)
        #expect(config.rotation?.signs.keys.sorted() == [256, 512])
        let output = try store.matrix("blk.0.ssm_out.weight"), down = try store.matrix("blk.1.ffn_down.weight")
        #expect(output.storage == .ternary && output.rotation?.heads == GGUFRotation.Heads(size: 32, keys: 4, repeats: 2))
        #expect(down.storage == .ternary && down.rotation?.columns == 512 && down.rotation?.heads == nil)
        #expect(try store.matrix("blk.0.ssm_beta.weight").rotation == nil)
        #expect(try GGUFWeightStore(url: file("tiny-bonsai-tied")).config.tiedOutput)
    }

    @Test(arguments: modelNames, [1, 5, 64]) func matchesLlama(name: String, batch: Int) throws {
        let store = try GGUFWeightStore(url: file(name))
        try check(try GGUFModel(store: store, maxContext: 256), try readReference(name), batch: batch, tolerance: TernaryModelTests.cpuTolerance)
    }

    /// Float32 に変換して保存しても、回転は同じように扱われる
    @Test(arguments: modelNames) func matchesLlamaAfterConversion(name: String) throws {
        let converted = TemporaryFile()
        try GGUFConverter.convert(gguf: file(name), to: converted.url, compact: false)
        let store = try GGUFWeightStore(url: converted.url)
        #expect(try store.matrix("token_embd.weight").storage == .float32)
        try check(try GGUFModel(store: store, maxContext: 256), try readReference(name), batch: 64, tolerance: TernaryModelTests.cpuTolerance)
    }

    #if canImport(Metal)
    /// ほかの GPU（Intel の Mac など）では、CPU に切り替わって同じ答えになる
    @Test(.enabled(if: !hasAppleGPU), arguments: modelNames) func fallsBackToCPU(name: String) throws {
        let made = try GGUFModelFactory.make(store: file(name), context: 256, useGPU: true)
        #expect(!made.isMetal && made.note != nil)
        try check(made.model, try readReference(name), batch: 64, tolerance: TernaryModelTests.cpuTolerance)
    }

    @Test(.enabled(if: hasAppleGPU, "Apple シリコンの GPU が要る"), arguments: modelNames) func matchesLlamaOnGPU(name: String) throws {
        let store = try GGUFWeightStore(url: file(name)), reference = try readReference(name)
        // 正解と同じ Float の KV キャッシュで比べる。1 個ずつ・少しずつ（行ごとの計算）と、たくさん（行列の掛け算。入力を半精度にするので、ずれが少し大きい）
        for (batch, tolerance) in [(1, Float(0.005)), (5, 0.005), (64, 0.05)] {
            try check(try GGUFMetalModel(store: store, maxContext: 256, cacheInHalf: false), reference, batch: batch, tolerance: tolerance)
        }
        let made = try GGUFModelFactory.make(store: file(name), context: 256, useGPU: true)
        #expect(made.isMetal, "GPU で計算できない: \(made.note ?? "")")
    }

    /// 本物と同じ大きさの行列（重みは乱数、層は 2 つだけ）で、GPU の計算が CPU と同じになる
    @Test(.enabled(if: hasAppleGPU, "Apple シリコンの GPU が要る"), arguments: [RandomModel.large, .medium]) func matchesCPUOnGPU(shape: RandomModel) throws {
        let file = TemporaryFile()
        try shape.write(to: file.url)
        let store = try GGUFWeightStore(url: file.url)
        let gpu = try GGUFMetalModel(store: store, maxContext: 512), cpu = try GGUFModel(store: store, maxContext: 512)
        print("行列の計算:", gpu.usesMatrixKernels, gpu.matrixNote)
        let clock = ContinuousClock()
        for count in [40, 1, 9, 5, 1, 2, 3, 4, 7] {
            let tokens = (0..<count).map { ($0 * 7 + cpu.length) % shape.vocabulary }
            var actual: [Float] = [], expected: [Float] = []
            let times = (try clock.measure { actual = try gpu.evaluate(tokens) }, try clock.measure { expected = try cpu.evaluate(tokens) })
            let difference = GGUFModelFactory.relativeDifference(actual, expected)
            print("\(count) 個: GPU \(times.0)・CPU \(times.1)・ずれ \(difference)")
            #expect(difference < 0.01, "位置 \(cpu.length): ずれ \(difference)")
        }
        // 続きを予想して一緒に確かめる時に、1 つ増やすとどれだけ延びるか
        let speeds = try (1...9).map { count -> String in
            var best = Double.infinity
            for _ in 0..<5 {
                _ = try gpu.evaluate(Array(repeating: 1, count: count))
                best = min(best, gpu.lastGPUSeconds)
            }
            return "\(count) 個 \((best * 100_000).rounded() / 100)"
        }
        print("\(shape.name) の 2 層の時間（ミリ秒）:", speeds.joined(separator: "、"))
    }
    #endif

    @Test func tokenizes() throws {
        let files = try GGUFTokenizer.files(from: try GGUFFile.open(file("tiny-bonsai")))
        let tokenizer = try HFTokenizer(tokenizerJSON: files.tokenizerJSON, tokenizerConfigJSON: files.tokenizerConfigJSON)
        let tokens = tokenizer.encode("<|im_start|>abc a光<|im_end|>", addSpecialTokens: true)
        // 「abc」「 a」は 1 つにまとまり、「光」は 3 バイト。先頭には何も足さない
        #expect(tokens.count == 7)
        #expect(tokens.first == tokenizer.tokenID(for: "<|im_start|>") && tokens.last == tokenizer.tokenID(for: "<|im_end|>"))
        #expect(tokenizer.eosToken == "<|im_end|>")
    }
}

/// 重みが乱数の、Ternary Bonsai 2 の形をしたモデル（DeltaNet の層と、ふつうの注意の層が 1 つずつ）
struct RandomModel: Sendable, CustomTestStringConvertible {
    var name: String
    var size: Int
    var feedForward: Int
    var block: Int
    /// 出力層が、埋め込みの表と共通
    var tied: Bool
    let vocabulary = 100

    static let large = RandomModel(name: "9B", size: 4096, feedForward: 12_288, block: 4096, tied: false)
    static let medium = RandomModel(name: "4B", size: 2560, feedForward: 9216, block: 512, tied: true)

    var testDescription: String { name }

    private struct Random {
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15

        mutating func next() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }

        /// −1〜1
        mutating func value() -> Float { Float(Int64(bitPattern: next()) >> 40) / Float(1 << 23) }
    }

    private struct Tensor {
        var name: String
        /// ggml の順（1 行の長さが先）
        var dimensions: [Int]
        var data: Data
        var type: GGUFTensorType
    }

    private static func number<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    private static func text(_ value: String) -> Data { number(UInt64(value.utf8.count)) + Data(value.utf8) }

    /// 値の種類の番号と、値
    private enum Value {
        case int(Int), float(Float), flag(Bool), text(String), ints([Int]), texts([String])

        var data: Data {
            switch self {
            case .int(let value): return number(UInt32(4)) + number(UInt32(value))
            case .float(let value): return number(UInt32(6)) + number(value.bitPattern)
            case .flag(let value): return number(UInt32(7)) + Data([value ? 1 : 0])
            case .text(let value): return number(UInt32(8)) + RandomModel.text(value)
            case .ints(let values): return Self.list(5, values.map { number(Int32($0)) })
            case .texts(let values): return Self.list(8, values.map { RandomModel.text($0) })
            }
        }

        private static func list(_ type: UInt32, _ items: [Data]) -> Data {
            var data = number(UInt32(9))
            data += number(type)
            data += number(UInt64(items.count))
            for item in items { data += item }
            return data
        }
    }

    func write(to url: URL) throws {
        var random = Random()
        let tensors = makeTensors(&random)
        let folded = tensors.filter { $0.type == .ptq1_0 && $0.name != "token_embd.weight" }.map(\.name)
        let widths = Set([size, 4096, feedForward]).sorted()
        let signs: [Int] = (0..<widths.reduce(0, +)).map { _ in random.next() & 1 == 0 ? 1 : -1 }
        let metadata: [(String, Value)] = [
            ("general.architecture", .text("qwen35")),
            ("qwen35.block_count", .int(2)), ("qwen35.context_length", .int(4096)), ("qwen35.embedding_length", .int(size)),
            ("qwen35.feed_forward_length", .int(feedForward)), ("qwen35.attention.head_count", .int(16)),
            ("qwen35.attention.head_count_kv", .int(4)), ("qwen35.attention.key_length", .int(256)),
            ("qwen35.attention.value_length", .int(256)), ("qwen35.attention.layer_norm_rms_epsilon", .float(1e-6)),
            ("qwen35.rope.dimension_count", .int(64)), ("qwen35.rope.dimension_sections", .ints([11, 11, 10, 0])),
            ("qwen35.rope.freq_base", .float(1e7)), ("qwen35.ssm.conv_kernel", .int(4)), ("qwen35.ssm.state_size", .int(128)),
            ("qwen35.ssm.group_count", .int(16)), ("qwen35.ssm.time_step_rank", .int(32)), ("qwen35.ssm.inner_size", .int(4096)),
            ("qwen35.full_attention_interval", .int(2)),
            ("prism.hadamard.version", .int(tied ? 2 : 1)), ("prism.hadamard.tied_output", .flag(tied)),
            ("prism.hadamard.block_size", .int(block)), ("prism.hadamard.transform", .text("normalized-sylvester-walsh-hadamard")),
            ("prism.hadamard.axis", .text("input-last-dimension")), ("prism.hadamard.sign_mode", .text("explicit")),
            ("prism.hadamard.weight_names", .texts(folded)), ("prism.hadamard.inverse_weight_names", .texts(["token_embd.weight"])),
            ("prism.hadamard.sign_widths", .ints(widths)),
            ("prism.hadamard.sign_values", .ints(signs)),
            ("prism.hadamard.gdn_v_grouped", .flag(true)),
        ]
        var header = Data(GGUFFile.magic)
        header += Self.number(UInt32(3))
        header += Self.number(UInt64(tensors.count))
        header += Self.number(UInt64(metadata.count))
        for (key, value) in metadata {
            header += Self.text(key)
            header += value.data
        }
        var offset = 0
        for tensor in tensors {
            header += Self.text(tensor.name)
            header += Self.number(UInt32(tensor.dimensions.count))
            for dimension in tensor.dimensions { header += Self.number(UInt64(dimension)) }
            header += Self.number(tensor.type.rawValue)
            header += Self.number(UInt64(offset))
            offset += (tensor.data.count + 31) / 32 * 32
        }
        header += Data(count: (32 - header.count % 32) % 32)
        _ = FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        try handle.write(contentsOf: header)
        for tensor in tensors {
            try handle.write(contentsOf: tensor.data)
            try handle.write(contentsOf: Data(count: (32 - tensor.data.count % 32) % 32))
        }
        try handle.close()
    }

    private func makeTensors(_ random: inout Random) -> [Tensor] {
        // 1 個ずつ乱数で作ると遅いので、乱数の並びを少しずつずらしながら写す（どんなバイトも、3 つの値の並びとして読める）
        var pool = Data()
        for _ in 0..<40_000 { pool += Self.number(random.next()) }
        pool.removeLast(3)
        var tensors: [Tensor] = []

        func matrix(_ name: String, _ rows: Int, _ columns: Int, scale: Float = 1.4) {
            let blocks = rows * columns / GGUFTernary.elements
            let base = scale / (Float(columns) * 2 / 3).squareRoot()
            let scales = (0..<61).map { _ in Half.fromFloat(base * (1 + 0.4 * random.value())) }
            var data = Data(capacity: blocks * GGUFTernary.bytes + pool.count)
            while data.count < blocks * GGUFTernary.bytes { data.append(pool) }
            data.removeSubrange((blocks * GGUFTernary.bytes)...)
            data.withUnsafeMutableBytes { bytes in
                for block in 0..<blocks {
                    bytes.storeBytes(of: scales[block % scales.count].littleEndian, toByteOffset: block * GGUFTernary.bytes + GGUFTernary.packed,
                                     as: UInt16.self)
                }
            }
            tensors.append(Tensor(name: name, dimensions: [columns, rows], data: data, type: .ptq1_0))
        }
        func floats(_ name: String, _ dimensions: [Int], _ make: () -> Float) {
            var data = Data()
            for _ in 0..<dimensions.reduce(1, *) { data += Self.number(make().bitPattern) }
            tensors.append(Tensor(name: name, dimensions: dimensions, data: data, type: .f32))
        }
        func norm(_ name: String, _ size: Int) { floats(name, [size]) { 1 + 0.3 * random.value() } }

        matrix("token_embd.weight", vocabulary, size, scale: 4)
        if !tied { matrix("output.weight", vocabulary, size, scale: 4) }
        norm("output_norm.weight", size)
        for (layer, isAttention) in [false, true].enumerated() {
            let p = "blk.\(layer)."
            norm(p + "attn_norm.weight", size)
            norm(p + "post_attention_norm.weight", size)
            if isAttention {
                matrix(p + "attn_q.weight", 8192, size)
                matrix(p + "attn_k.weight", 1024, size)
                matrix(p + "attn_v.weight", 1024, size)
                norm(p + "attn_q_norm.weight", 256)
                norm(p + "attn_k_norm.weight", 256)
                matrix(p + "attn_output.weight", size, 4096)
            } else {
                matrix(p + "attn_qkv.weight", 8192, size)
                matrix(p + "attn_gate.weight", 4096, size)
                floats(p + "ssm_conv1d.weight", [4, 8192]) { 0.8 * random.value() }
                let small = 2 / Float(size).squareRoot()
                floats(p + "ssm_alpha.weight", [size, 32]) { small * random.value() }
                floats(p + "ssm_beta.weight", [size, 32]) { small * random.value() }
                floats(p + "ssm_a", [32]) { 1.4 + 1.3 * random.value() }
                floats(p + "ssm_dt.bias", [32]) { -3 + 2 * random.value() }
                norm(p + "ssm_norm.weight", 128)
                matrix(p + "ssm_out.weight", size, 4096)
            }
            matrix(p + "ffn_gate.weight", feedForward, size)
            matrix(p + "ffn_up.weight", feedForward, size)
            matrix(p + "ffn_down.weight", size, feedForward)
        }
        return tensors
    }
}
