import CryptoKit
import Foundation

/// 端末内で議事録を作る GGUF モデル
struct LocalModel: Sendable, Equatable {
    var name: String
    var file: String
    var url: URL
    var bytes: Int64
    var sha256: String

    /// 標準のモデル。考えてから答える LFM3-1.7B の 4bit 版。
    static let standard = LocalModel(
        name: "LFM3-1.7B",
        file: "LFM3-1.7B-QAD-Q4_0.gguf",
        url: URL(string: "https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF/resolve/cd0c74c575b5c416f3011b5b4c298077f26ca8c2/LFM3-1.7B-QAD-Q4_0.gguf")!,
        bytes: 1_049_615_680,
        sha256: "43a7d09a0e9cba91b63eb7052488b9564569bddfd65754d2e426465e572a7452")

    enum Failure: LocalizedError {
        case broken

        var errorDescription: String? { "ダウンロードしたモデルが壊れています。もう一度ダウンロードしてください。" }
    }

    /// 途中で切れたり書き換えられたりしていないか確かめる
    func verify(_ file: URL) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try autoreleasepool(invoking: { try handle.read(upToCount: 4 << 20) }), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == sha256 else { throw Failure.broken }
    }

    // MARK: 変換

    /// 計算に使う形に変えた重み。最後に置くので、これがあれば変換は終わっている。
    static func weights(in folder: URL) -> URL { folder.appending(path: "model.llw") }

    static func isConverted(_ folder: URL) -> Bool { FileManager.default.fileExists(atPath: weights(in: folder).path) }

    /// GGUF を、計算に使う形に変えて folder に置く。Task を取り消すと止まる。
    static func convert(_ gguf: URL, to folder: URL, progress: @escaping (Double) -> Void) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // 前に途中で終わった時の残りを消す
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            try FileManager.default.removeItem(at: file)
        }
        let tokenizer = try GGUFTokenizer.files(from: GGUFFile.open(gguf))
        try tokenizer.tokenizerJSON.write(to: folder.appending(path: "tokenizer.json"))
        try tokenizer.tokenizerConfigJSON.write(to: folder.appending(path: "tokenizer_config.json"))
        try GGUFConverter.convert(gguf: gguf, to: weights(in: folder), progress: progress, isCancelled: { Task.isCancelled })
    }
}
