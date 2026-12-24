import Foundation

/// アプリの版。GitHub の version.json と比べて、新しい版が出たことを知らせる。
struct AppVersion: Codable, Equatable, Sendable {
    /// 出すたびに 1 つ増やす。version.json の build も同じにする。
    static let build = 6

    var build: Int
    /// 出した日
    var date: Day
    /// 変わった所
    var changes: [String]

    var isNew: Bool { build > AppVersion.build }

    private static let place = "https://raw.githubusercontent.com/prak59459-create/jugyogijiroku/main/version.json"
    /// 新しい版の全部のファイル。ふだんは AppUpdate で、変わったファイルだけを入れる。
    static let zip = URL(string: "https://github.com/prak59459-create/jugyogijiroku/archive/refs/heads/main.zip")!

    static func latest(session: URLSession = .shared) async throws -> AppVersion {
        guard let url = URL(string: place) else { throw URLError(.badURL) }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(AppVersion.self, from: data)
    }
}
