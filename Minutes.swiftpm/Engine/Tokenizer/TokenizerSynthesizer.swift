import Foundation

/// GGUF に入った語彙から tokenizer.json と同じ内容を作るための部品。
/// Hugging Face の `transformers` が「遅いトークナイザ」から変換するときと同じ規則で作る。
public enum TokenizerSynthesizer {
    // MARK: - 追加トークン

    struct AddedToken {
        var id: Int
        var content: String
        var special: Bool
        var lstrip = false
        var rstrip = false
        var normalized = false

        var json: [String: Any] {
            ["id": id, "content": content, "single_word": false, "lstrip": lstrip, "rstrip": rstrip,
             "normalized": normalized, "special": special]
        }
    }

    // MARK: - SentencePiece

    /// SentencePiece の 1 つのピース
    public struct Piece {
        public enum Kind: Int { case normal = 1, unknown, control, userDefined, unused, byte }
        public var text: String
        public var score: Float
        public var kind: Kind

        public init(text: String, score: Float, kind: Kind) {
            self.text = text
            self.score = score
            self.kind = kind
        }
    }

    struct SentencePieceModel {
        var pieces: [Piece]
        /// 1 = Unigram, 2 = BPE
        var modelType: Int
        var byteFallback: Bool
        var addDummyPrefix: Bool
        var bosID: Int?
        var eosID: Int?
        var unkID: Int?
    }

    /// SentencePiece（BPE）のピースの一覧から tokenizer.json を作る（GGUF に入った語彙からも使う）
    static func sentencePieceJSON(_ model: SentencePieceModel, addBos: Bool) -> [String: Any] {
        var vocab: [String: Int] = [:]
        vocab.reserveCapacity(model.pieces.count)
        for (id, piece) in model.pieces.enumerated() where vocab[piece.text] == nil { vocab[piece.text] = id }

        // 結合規則: 各ピースを 2 つに分けて、両方が語彙にあるもの。ピースのスコアの高い順（同じなら左・右の ID 順）
        var merges: [(left: String, right: String, score: Float, order: Int)] = []
        var order = 0
        for piece in model.pieces {
            let scalars = Array(piece.text.unicodeScalars)
            guard scalars.count > 1 else { continue }
            var local: [(String, String, Int, Int)] = []
            for split in 1..<scalars.count {
                let left = String(String.UnicodeScalarView(scalars[..<split]))
                let right = String(String.UnicodeScalarView(scalars[split...]))
                if let leftID = vocab[left], let rightID = vocab[right] { local.append((left, right, leftID, rightID)) }
            }
            local.sort { ($0.2, $0.3) < ($1.2, $1.3) }
            for item in local {
                merges.append((item.0, item.1, piece.score, order))
                order += 1
            }
        }
        merges.sort { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }

        var added: [[String: Any]] = []
        for (id, piece) in model.pieces.enumerated() where piece.kind == .control || piece.kind == .unknown || piece.kind == .userDefined {
            added.append(AddedToken(id: id, content: piece.text, special: piece.kind != .userDefined).json)
        }
        let unkToken = model.unkID.flatMap { $0 < model.pieces.count ? model.pieces[$0].text : nil }
        var normalizers: [[String: Any]] = []
        if model.addDummyPrefix { normalizers.append(["type": "Prepend", "prepend": "▁"]) }
        normalizers.append(["type": "Replace", "pattern": ["String": " "], "content": "▁"])
        var decoders: [[String: Any]] = [
            ["type": "Replace", "pattern": ["String": "▁"], "content": " "],
            ["type": "ByteFallback"],
            ["type": "Fuse"],
        ]
        if model.addDummyPrefix { decoders.append(["type": "Strip", "content": " ", "start": 1, "stop": 0]) }

        var root: [String: Any] = [
            "version": "1.0",
            "truncation": NSNull(),
            "padding": NSNull(),
            "added_tokens": added,
            "normalizer": ["type": "Sequence", "normalizers": normalizers],
            "pre_tokenizer": NSNull(),
            "decoder": ["type": "Sequence", "decoders": decoders],
            "model": [
                "type": "BPE", "dropout": NSNull(), "unk_token": unkToken.map { $0 as Any } ?? NSNull(),
                "continuing_subword_prefix": NSNull(), "end_of_word_suffix": NSNull(), "fuse_unk": true,
                "byte_fallback": model.byteFallback, "ignore_merges": false,
                "vocab": vocab, "merges": merges.map { [$0.left, $0.right] },
            ] as [String: Any],
        ]
        if addBos, let bos = model.bosID, bos < model.pieces.count {
            let token = model.pieces[bos].text
            root["post_processor"] = [
                "type": "TemplateProcessing",
                "single": [["SpecialToken": ["id": token, "type_id": 0]], ["Sequence": ["id": "A", "type_id": 0]]],
                "pair": [["SpecialToken": ["id": token, "type_id": 0]], ["Sequence": ["id": "A", "type_id": 0]],
                         ["SpecialToken": ["id": token, "type_id": 1]], ["Sequence": ["id": "B", "type_id": 1]]],
                "special_tokens": [token: ["id": token, "ids": [bos], "tokens": [token]]],
            ] as [String: Any]
        } else {
            root["post_processor"] = NSNull()
        }
        return root
    }

    // MARK: - バイト単位の BPE

    /// Qwen の前処理の正規表現
    static let qwenPattern = #"(?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}| ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+"#
    /// Llama 3 / tiktoken（cl100k）の前処理の正規表現
    static let llama3Pattern = #"(?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}{1,3}| ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+"#

    static func splitThenByteLevel(_ pattern: String) -> [String: Any] {
        [
            "type": "Sequence",
            "pretokenizers": [
                ["type": "Split", "pattern": ["Regex": pattern], "behavior": "Isolated", "invert": false],
                ["type": "ByteLevel", "add_prefix_space": false, "trim_offsets": false, "use_regex": false],
            ],
        ]
    }
}
