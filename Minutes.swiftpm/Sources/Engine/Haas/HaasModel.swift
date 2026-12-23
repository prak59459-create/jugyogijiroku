import Foundation

/// 日本語の文字起こしモデル Haas（Third Intelligence）の GGUF。
/// 重みはファイルをメモリに対応づけておき、計算する所だけを Float に戻して使う。
final class HaasModel: @unchecked Sendable {
    struct Config {
        // 音声からスペクトログラムへ
        var sampleRate: Int
        var transformSize: Int
        var windowSize: Int
        var hop: Int
        var bins: Int
        var preemphasis: Float
        var logGuard: Float
        var spectrogramEpsilon: Float
        // 音の並びを読む部分（エンコーダー）
        var layers: Int
        var width: Int
        var heads: Int
        var expansion: Int
        var kernel: Int
        var stages: Int
        var layerEpsilon: Float
        var positionBase: Double
        // 前に書いた文字を覚える部分
        var memoryWidth: Int
        var memoryLayers: Int
        var memoryHeads: Int
        var keySize: Int
        var valueSize: Int
        var taps: Int
        var memoryEpsilon: Float
        var keyEpsilon: Float
        // 次の文字を決める部分
        var jointWidth: Int
        var vocabulary: Int
        var durations: [Int]
        var maximumRepeats: Int
        /// 書き方の種類。先頭は標準（話したとおり）。
        var modes: [String]

        /// 文字を出さずに進む時の番号
        var blank: Int { vocabulary }
        /// エンコーダーの 1 コマの長さ（音声の標本の数）
        var samplesPerFrame: Int { hop << stages }
        var secondsPerFrame: Double { Double(samplesPerFrame) / Double(sampleRate) }

        /// stage 回だけ半分にした後の長さ
        func reduced(_ length: Int, stage: Int) -> Int {
            (0..<stage).reduce(length) { length, _ in (length - 1) / 2 + 1 }
        }
    }

    /// 計算する時に Float に戻す行列
    struct Matrix {
        var source: UnsafeRawPointer
        var type: GGUFTensorType
        var rows: Int
        var columns: Int

        var count: Int { rows * columns }

        func unpack(rows range: Range<Int>, into out: UnsafeMutablePointer<Float>) {
            let block = type.block
            HaasModel.unpack(type, source + range.lowerBound * columns / block.elements * block.bytes, count: range.count * columns, into: out)
        }
    }

    let config: Config
    let file: GGUFFile
    private let mapped: MappedFile

    init(url: URL) throws {
        file = try GGUFFile.open(url)
        mapped = try MappedFile(url: url)
        config = try HaasModel.config(of: file)
    }

    // MARK: 重み

    /// 小さな重み。ファイルの中の値をそのまま指す。
    func vector(_ name: String, count: Int) throws -> UnsafePointer<Float> {
        let (source, type) = try find(name, count: count)
        guard type == .f32, Int(bitPattern: source) % MemoryLayout<Float>.alignment == 0 else { throw GGUFError.unsupportedTensorType(type.name) }
        return source.assumingMemoryBound(to: Float.self)
    }

    func matrix(_ name: String, rows: Int, columns: Int) throws -> Matrix {
        let (source, type) = try find(name, count: rows * columns)
        guard [.f32, .f16, .q8_0].contains(type), columns % type.block.elements == 0 else { throw GGUFError.unsupportedTensorType(type.name) }
        return Matrix(source: source, type: type, rows: rows, columns: columns)
    }

    /// 重みを Float に戻して書く
    func read(_ name: String, count: Int, into out: UnsafeMutablePointer<Float>) throws {
        try matrix(name, rows: 1, columns: count).unpack(rows: 0..<1, into: out)
    }

    /// Float に戻した重み
    func values(_ name: String, count: Int) throws -> HaasBuffer {
        let buffer = HaasBuffer(count)
        try read(name, count: count, into: buffer.pointer)
        return buffer
    }

    /// Float に戻して、行と列を入れ替えた重み（columns × rows）
    func transposed(_ name: String, rows: Int, columns: Int) throws -> HaasBuffer {
        let buffer = try values(name, count: rows * columns), turned = HaasBuffer(rows * columns)
        withExtendedLifetime(buffer) {
            HaasMath.transpose(buffer.pointer, rows: rows, columns: columns, into: turned.pointer)
        }
        return turned
    }

    private func find(_ name: String, count: Int) throws -> (UnsafeRawPointer, GGUFTensorType) {
        guard let tensor = file.tensor(name) else { throw GGUFError.missingTensor(name) }
        guard let type = tensor.type, let bytes = tensor.byteCount, tensor.elementCount == count else { throw GGUFError.invalid(name) }
        let offset = file.fileOffset(of: tensor)
        guard offset + bytes <= mapped.count else { throw GGUFError.truncated(needed: offset + bytes) }
        return (mapped.pointer + offset, type)
    }

    private static func unpack(_ type: GGUFTensorType, _ source: UnsafeRawPointer, count: Int, into out: UnsafeMutablePointer<Float>) {
        switch type {
        case .q8_0: HaasMath.unpackQ8(source, count: count, into: out)
        case .f16: HaasMath.unpackHalf(source, count: count, into: out)
        default: memcpy(out, source, count * MemoryLayout<Float>.size)
        }
    }

    // MARK: 設定

    private static func config(of file: GGUFFile) throws -> Config {
        guard file.architecture == "haas" else { throw GGUFError.unsupportedArchitecture(file.architecture) }
        func int(_ key: String) throws -> Int {
            guard let value = file.int("haas." + key) else { throw GGUFError.missingMetadata("haas." + key) }
            return value
        }
        func number(_ key: String) throws -> Double {
            guard let value = file.double("haas." + key) else { throw GGUFError.missingMetadata("haas." + key) }
            return value
        }
        let factor = try int("encoder.subsampling_factor"), keySize = try int("prednet.kda_head_dim")
        let valueRatio = try number("prednet.kda_expand_v")
        let config = Config(
            sampleRate: try int("sample_rate"), transformSize: try int("preprocessor.n_fft"), windowSize: try int("preprocessor.win_length"),
            hop: try int("preprocessor.hop_length"), bins: try int("preprocessor.n_mels"), preemphasis: Float(try number("preprocessor.preemph")),
            logGuard: Float(try number("preprocessor.log_zero_guard_value")), spectrogramEpsilon: Float(try number("preprocessor.normalize_eps")),
            layers: try int("encoder.n_layers"), width: try int("encoder.d_model"), heads: try int("encoder.n_heads"),
            expansion: try int("encoder.ff_expansion_factor"), kernel: try int("encoder.conv_kernel_size"), stages: factor.trailingZeroBitCount,
            layerEpsilon: Float(try number("encoder.layer_norm_eps")), positionBase: try number("encoder.pos_emb_base"),
            memoryWidth: try int("prednet.pred_hidden"), memoryLayers: try int("prednet.pred_rnn_layers"), memoryHeads: try int("prednet.kda_num_heads"),
            keySize: keySize, valueSize: Int(Double(keySize) * valueRatio), taps: try int("prednet.kda_conv_size"),
            memoryEpsilon: Float(try number("prednet.norm_eps")), keyEpsilon: Float(try number("prednet.qk_l2norm_eps")),
            jointWidth: try int("joint.joint_hidden"), vocabulary: try int("vocab_size"),
            durations: file.metadata["haas.decoding.durations"]?.intArray ?? [], maximumRepeats: try int("decoding.max_symbols"),
            modes: [file.string("haas.modes.default") ?? ""] + (file.metadata["haas.modes.tags"]?.stringArray ?? []))
        // 計算のしかたが違うものは、間違った文字を出す前に断る
        let expected: [String: String] = [
            "preprocessor.normalize": "per_feature", "preprocessor.log_zero_guard_type": "add", "encoder.subsampling": "dw_striding",
            "encoder.self_attention_model": "rel_pos", "encoder.conv_norm_type": "batch_norm", "joint.activation": "relu",
        ]
        for (key, value) in expected where file.string("haas." + key) != value { throw GGUFError.invalid("haas." + key) }
        for key in ["encoder.xscaling", "encoder.untie_biases", "encoder.batch_norm_folded", "prednet.kda_final_norm", "prednet.blank_as_pad"]
        where file.bool("haas." + key) != true { throw GGUFError.invalid("haas." + key) }
        guard try number("preprocessor.mag_power") == 2, file.bool("haas.encoder.use_bias") != true, 1 << config.stages == factor,
              config.stages > 0, config.kernel % 2 == 1, config.width % config.heads == 0, config.width % 2 == 0,
              config.bins % factor == 0, !config.durations.isEmpty, config.durations.allSatisfy({ $0 >= 0 }), config.maximumRepeats > 0,
              try int("blank_id") == config.vocabulary, file.metadata["tokenizer.ggml.tokens"]?.count == config.vocabulary
        else { throw GGUFError.invalid("haas") }
        return config
    }
}
