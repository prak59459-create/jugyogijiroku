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

    public static let all: [AppPart] = [kana, voices, focus] + fonts.map(\.part)

    /// キーボードが使う、かな漢字変換の辞書
    public static let kana = AppPart.shared("kana.dictionary", 20_628_592, "6f30b4ca260545da6087d47afcb43a50ca9e48cfae29aeaebcacaa0c75161cff")
    /// 話している人を見分けるモデル
    public static let voices = AppPart.shared("voices.gguf", 7_532_960, "6d99ab256296688984ca2aed77a3de9126f2e8532e491628ffcd8cd9eb72c4ee")
    /// 先生の声だけを追って聞き直すための、声紋のモデル
    public static let focus = AppPart.shared("focus.gguf", 14_249_184, "35bc5655f10c9dd8cf05ee0aad24a1eb617121a592feed6e9bf292fb1ae5119c")

    /// 着せかえのデザインの、見出しの字体
    public static let fonts: [(name: String, part: AppPart)] = [
        ("note", font("font-note.ttf", 2_107_896, "a4289f6bbcdafa55c8b5d5fe7f7eeb77f4d9f89c8d03bb8cb6e850299ab51ea6")),
        ("board", font("font-board.ttf", 1_252_076, "b64e4efc7f0304846ee0aa5897ec4677d13dc0b64a75c8edd80ae744cf3bc9c8")),
        ("station", font("font-station.ttf", 919_596, "46534aad33af9d9aa502d455578435cc68cf3611e44c302a56b2c61cbe426cba")),
        ("dots", font("font-dots.ttf", 714_512, "1973d7f03d11eef0ac09ffea7c15f1d63ae32e3067ebc9447c65e938642940ac")),
        ("stars", font("font-stars.ttf", 2_215_796, "6213bf16fed7c2798477d3d8e8bb1c17bb2b2d06bf93e698f4ae4565db55fe15")),
        ("tape", font("font-tape.ttf", 835_484, "61a8a7ad415bd96dd7fda750ac0b316e8359e30d8142705c8db8f5a983f4c1ff")),
        ("pop", font("font-pop.ttf", 917_740, "50d43116315d2192ec059c5c8a25d30987cfcf0498497bb881bc95e803f1278a", in: "107f887563729c3a4376e7e77d9dc5b76d9eb0c2")),
        ("ink", font("font-ink.ttf", 3_072_296, "24b74d22344cd20e3ac22b36889ae9b94083fd38413ad39890a95c759600921e")),
    ]

    private static func font(_ file: String, _ bytes: Int64, _ sha256: String, in version: String = "8d85f2458c22fd1104bc57ef09eca072502cc036") -> AppPart {
        let place = "https://raw.githubusercontent.com/prak59459-create/jugyogijiroku/\(version)/Parts/"
        return AppPart(file: file, bytes: bytes, sha256: sha256, url: URL(string: place + file)!)
    }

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
