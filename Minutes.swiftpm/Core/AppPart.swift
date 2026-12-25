import Foundation

/// アプリを初めて開いた時に、GitHub から受け取る大きなファイル。
/// アプリの中に入れておくと、Swift Playground がビルドのたびに写すことになり、ビルドが重くなる。
public struct AppPart: Sendable, Equatable {
    public enum Failure: LocalizedError {
        case broken

        public var errorDescription: String? { "受け取ったファイルが壊れていました。もう一度押してください。" }
    }

    public var file: String
    public var bytes: Int64
    var sha256: String
    public var url: URL

    public static let all: [AppPart] = [kana, voices, focus]

    /// キーボードが使う、かな漢字変換の辞書
    public static let kana = AppPart.shared("kana.dictionary", 20_628_592, "6f30b4ca260545da6087d47afcb43a50ca9e48cfae29aeaebcacaa0c75161cff")
    /// 話している人を見分けるモデル
    public static let voices = AppPart.shared("voices.gguf", 7_532_960, "6d99ab256296688984ca2aed77a3de9126f2e8532e491628ffcd8cd9eb72c4ee")
    /// 先生の声だけを追って聞き直すための、声紋のモデル
    public static let focus = AppPart.shared("focus.gguf", 14_249_184, "35bc5655f10c9dd8cf05ee0aad24a1eb617121a592feed6e9bf292fb1ae5119c")

    /// GitHub の Parts にあるもの。中身を変えたら、それが入った版の場所に直す。
    private static func shared(_ file: String, _ bytes: Int64, _ sha256: String) -> AppPart {
        let place = "https://raw.githubusercontent.com/prak59459-create/jugyogijiroku/42473c702c4211a1c3b3aa8c2a6e5f1ee68124b0/Minutes.swiftpm/Sources/Resources/"
        return AppPart(file: file, bytes: bytes, sha256: sha256, url: URL(string: place + file)!)
    }

    /// folder になければ受け取る。壊れていないか確かめてから置くので、あれば使える。
    public func fetch(into folder: URL, configuration: URLSessionConfiguration = .default) async throws {
        let manager = FileManager.default
        let place: URL = folder.appending(path: file), received: URL = place.appendingPathExtension("new")
        guard !manager.fileExists(atPath: place.path) else { return }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        if !manager.fileExists(atPath: received.path) {
            try await ResumableDownload.run(from: url, to: received, bytes: bytes, configuration: configuration) { _ in }
        }
        let found: String = try await DispatchQueue.global(qos: .userInitiated).run { try Fingerprint.of(file: received) }
        guard found == sha256 else {
            // 次は最初から取り直す
            try manager.removeItem(at: received)
            throw Failure.broken
        }
        try manager.moveItem(at: received, to: place)
    }
}
