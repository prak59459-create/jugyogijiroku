import CryptoKit
import Foundation
import MinutesEngine

/// 端末内で使う GGUF モデル
public struct LocalModel: Sendable, Equatable {
    /// 文章を書くモデルへの、話しかけ方
    public enum Chat: Sendable {
        case lfm3, bonsai
    }

    public var name: String
    /// 利用条件などが書かれたページ
    public var page: URL
    public var file: String
    public var url: URL
    public var bytes: Int64
    var sha256: String
    /// 計算に使う形に変えてから置く。false なら、GGUF のまま読む。
    public var isConverted: Bool
    /// 文字起こしのモデルにはない
    public var chat: Chat? = nil
    /// 計算する時に、重みのほかに使うメモリのおよその量（バイト）
    public var working: Int64 = 700_000_000

    public static let all = [bonsai, lfm3, transcriber]

    /// 議事録を書くモデル。90 億個の重みを、どれも −1・0・+1 だけにして 2GB に収めたもの。
    public static let bonsai = LocalModel(
        name: "Ternary Bonsai 2 9B",
        page: URL(string: "https://huggingface.co/prism-ml/Ternary-Bonsai-2-9B-gguf")!,
        file: "Ternary-Bonsai-2-9B-PTQ1_0.gguf",
        url: URL(string: "https://huggingface.co/prism-ml/Ternary-Bonsai-2-9B-gguf/resolve/82265ccc78ddaac4700286a35e9badcc32376dd9/Ternary-Bonsai-2-9B-PTQ1_0.gguf")!,
        bytes: 1_997_486_976,
        sha256: "3561df7ac7d26a71ffa991ac2db740b10841c3a350aa2676ccd3ff5d428b4e8b",
        isConverted: false, chat: .bonsai, working: 900_000_000)

    /// 議事録を書く、軽いモデル。考えてから答える LFM3-1.7B の 4bit 版。
    public static let lfm3 = LocalModel(
        name: "LFM3-1.7B",
        page: URL(string: "https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF")!,
        file: "LFM3-1.7B-QAD-Q4_0.gguf",
        url: URL(string: "https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF/resolve/cd0c74c575b5c416f3011b5b4c298077f26ca8c2/LFM3-1.7B-QAD-Q4_0.gguf")!,
        bytes: 1_049_615_680,
        sha256: "43a7d09a0e9cba91b63eb7052488b9564569bddfd65754d2e426465e572a7452",
        isConverted: true, chat: .lfm3)

    /// 授業の後に、録音を文字にするモデル。日本語だけを扱う Haas-ja-v1.5 の 8bit 版。
    public static let transcriber = LocalModel(
        name: "Haas-ja-v1.5",
        page: URL(string: "https://huggingface.co/third-intelligence/Haas-ja-v1.5-GGUF")!,
        file: "haas-ja-v1.5-q8_0.gguf",
        url: URL(string: "https://huggingface.co/third-intelligence/Haas-ja-v1.5-GGUF/resolve/eee41edbda83f73f995d07d05a6e4444dbb32255/haas-ja-v1.5-q8_0.gguf")!,
        bytes: 664_900_384,
        sha256: "c404b511ed429131c60292aaea0d5f66d7fcf6dbfa29b56fffe2ed69becfa690",
        isConverted: false)

    public enum Failure: Guided {
        case broken

        public var errorDescription: String? { "ダウンロードしたモデルが壊れています。もう一度ダウンロードしてください。" }
        public var step: NextStep? { .models }
    }

    /// 途中で切れたり書き換えられたりしていないか確かめる
    public func verify(_ file: URL) throws {
        guard try Fingerprint.of(file: file) == sha256 else { throw Failure.broken }
    }

    // MARK: 入れる前に確かめる

    /// メモリが memory バイトの iPad で動く見込みがあるか。アプリが使えるのは、端末のメモリの一部だけ。
    public func fits(in memory: UInt64) -> Bool { Double(bytes + working) < Double(memory) * 0.7 }

    /// 入れるのに要る空き容量。変える時は、もう 1 つ分が要る。GGUF より 1 割ほど大きくなる。
    public func space(having downloaded: Int64) -> Int64 { (bytes - downloaded) + (isConverted ? bytes / 10 * 12 : 0) + 300_000_000 }

    // MARK: 使える形にする

    /// 計算する時に読むファイル。最後に置くので、これがあれば使える。
    public func weights(in folder: URL) -> URL { folder.appending(path: isConverted ? "model.llw" : "model.gguf") }

    public func isReady(in folder: URL) -> Bool { FileManager.default.fileExists(atPath: weights(in: folder).path) }

    /// ダウンロードした GGUF を、使える形にして folder に置く。Task を取り消すと止まる。
    public func prepare(_ gguf: URL, in folder: URL, progress: @escaping (Double) -> Void) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // 前に途中で終わった時の残りを消す
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            try FileManager.default.removeItem(at: file)
        }
        if chat != nil {
            let tokenizer = try GGUFTokenizer.files(from: GGUFFile.open(gguf))
            try tokenizer.tokenizerJSON.write(to: folder.appending(path: "tokenizer.json"))
            try tokenizer.tokenizerConfigJSON.write(to: folder.appending(path: "tokenizer_config.json"))
        }
        if isConverted {
            try GGUFConverter.convert(gguf: gguf, to: weights(in: folder), progress: progress, isCancelled: { Task.isCancelled })
        } else {
            try FileManager.default.moveItem(at: gguf, to: weights(in: folder))
        }
    }
}

/// 中身が同じかどうかを見分けるための、短い目印
enum Fingerprint {
    static func of(_ text: String) -> String { self.text(SHA256.hash(data: Data(text.utf8))) }
    static func text(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    /// 大きなファイルを、少しずつ読んで調べる。Task を取り消すと止まる。
    static func of(file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try autoreleasepool(invoking: { try handle.read(upToCount: 4 << 20) }), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        return text(hash.finalize())
    }
}

/// 議事録を書くモデルの選び方
public enum WriterModel: String, Codable, CaseIterable, Identifiable, Sendable {
    /// 正確だが遅い
    case bonsai
    /// 軽くて速い
    case lfm3

    public var id: String { rawValue }

    public var model: LocalModel {
        switch self {
        case .bonsai: .bonsai
        case .lfm3: .lfm3
        }
    }
}
