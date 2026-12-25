import Foundation

/// 日本語の文字起こしモデル Haas（Third Intelligence）の GGUF
public final class HaasModel: HaasWeights, @unchecked Sendable {
    public struct Config {
        // 音声からスペクトログラムへ
        public var sampleRate: Int
        var transformSize: Int
        var windowSize: Int
        public var hop: Int
        public var bins: Int
        var preemphasis: Float
        var logGuard: Float
        var spectrogramEpsilon: Float
        // 音の並びを読む部分（エンコーダー）
        var layers: Int
        public var width: Int
        public var heads: Int
        var expansion: Int
        var kernel: Int
        public var stages: Int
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
        /// 決まった人の声だけを追う時に渡す、声紋の長さ。追えないモデルでは 0。
        public var voiceSize: Int

        public init(
            sampleRate: Int,
            transformSize: Int,
            windowSize: Int,
            hop: Int,
            bins: Int,
            preemphasis: Float,
            logGuard: Float,
            spectrogramEpsilon: Float,
            layers: Int,
            width: Int,
            heads: Int,
            expansion: Int,
            kernel: Int,
            stages: Int,
            layerEpsilon: Float,
            positionBase: Double,
            memoryWidth: Int,
            memoryLayers: Int,
            memoryHeads: Int,
            keySize: Int,
            valueSize: Int,
            taps: Int,
            memoryEpsilon: Float,
            keyEpsilon: Float,
            jointWidth: Int,
            vocabulary: Int,
            durations: [Int],
            maximumRepeats: Int,
            modes: [String],
            voiceSize: Int
        ) {
            self.sampleRate = sampleRate
            self.transformSize = transformSize
            self.windowSize = windowSize
            self.hop = hop
            self.bins = bins
            self.preemphasis = preemphasis
            self.logGuard = logGuard
            self.spectrogramEpsilon = spectrogramEpsilon
            self.layers = layers
            self.width = width
            self.heads = heads
            self.expansion = expansion
            self.kernel = kernel
            self.stages = stages
            self.layerEpsilon = layerEpsilon
            self.positionBase = positionBase
            self.memoryWidth = memoryWidth
            self.memoryLayers = memoryLayers
            self.memoryHeads = memoryHeads
            self.keySize = keySize
            self.valueSize = valueSize
            self.taps = taps
            self.memoryEpsilon = memoryEpsilon
            self.keyEpsilon = keyEpsilon
            self.jointWidth = jointWidth
            self.vocabulary = vocabulary
            self.durations = durations
            self.maximumRepeats = maximumRepeats
            self.modes = modes
            self.voiceSize = voiceSize
        }

        /// 文字を出さずに進む時の番号
        public var blank: Int { vocabulary }
        /// エンコーダーの 1 コマの長さ（音声の標本の数）
        var samplesPerFrame: Int { hop << stages }
        var secondsPerFrame: Double { Double(samplesPerFrame) / Double(sampleRate) }

        /// stage 回だけ半分にした後の長さ
        func reduced(_ length: Int, stage: Int) -> Int {
            (0..<stage).reduce(length) { length, _ in (length - 1) / 2 + 1 }
        }
    }

    public let config: Config

    init(url: URL) throws {
        let file = try GGUFFile.open(url)
        config = try HaasModel.config(of: file)
        try super.init(url: url, file: file)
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
        // エンコーダーの入り口で、声紋から決めた値を掛けて足すものだけに対応している
        let canFollow = file.string("haas.speaker.kind") == "film" && file.metadata["haas.speaker.layers"]?.intArray == [0]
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
            modes: [file.string("haas.modes.default") ?? ""] + (file.metadata["haas.modes.tags"]?.stringArray ?? []),
            voiceSize: canFollow ? file.int("haas.speaker.embedding_dim") ?? 0 : 0)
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
