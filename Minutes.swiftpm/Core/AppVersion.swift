import Foundation
import MinutesEngine

/// アプリの版。GitHub の version.json と比べて、新しい版が出たことを知らせる。
public struct AppVersion: Codable, Equatable, Sendable {
    /// 出すたびに 1 つ増やす。version.json の build も同じにする。
    public static let build = 8

    public var build: Int
    /// 出した日
    public var date: Day
    /// 変わった所
    public var changes: [String]

    public var isNew: Bool { build > AppVersion.build }

    private static let place = "https://raw.githubusercontent.com/prak59459-create/jugyogijiroku/main/version.json"
    /// 新しい版の全部のファイル。ふだんは AppUpdate で、変わったファイルだけを入れる。
    public static let zip = URL(string: "https://github.com/prak59459-create/jugyogijiroku/archive/refs/heads/main.zip")!

    public static func latest(session: URLSession = .shared) async throws -> AppVersion {
        guard let url = URL(string: place) else { throw URLError(.badURL) }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(AppVersion.self, from: data)
    }
}
