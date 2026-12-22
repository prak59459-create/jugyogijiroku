import Foundation
import Security

enum SummaryEngine: String, Codable, CaseIterable, Identifiable {
    case local, openAI
    var id: String { rawValue }

    var label: String { self == .local ? "端末内 (LFM)" : "OpenAI" }
}

struct AppSettings: Codable, Equatable {
    var timetable = Timetable()
    var templates = SubjectTemplate.standard
    var glossary = Glossary()

    /// 録音中にも文字起こしを表示する
    var liveTranscription = true
    /// 授業が終わってから録音を止めるまでの分
    var stopMargin = 3

    /// 録音が終わったら議事録まで自動で作る
    var autoSummary = true
    var engine = SummaryEngine.local
    /// 考えてから書く。遅いが、締切の日付や聞き間違いに強い。
    var thinks = true
    var openAIModel = OpenAIWriter.defaultModel

    /// iPad のキーボードの代わりに、アプリの中のキーボードで打つ
    var appKeyboard = true

    var serverURL: URL?
    var deviceID: String?

    var subjects: [String] { templates.map(\.subject) }
}

extension AppSettings {
    /// 項目が増えても古い設定を読めるように、ない項目は標準の値にする
    init(from decoder: Decoder) throws {
        self.init()
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws {
            if let found = try fields.decodeIfPresent(T.self, forKey: key) { value = found }
        }
        try read(.timetable, &timetable)
        try read(.templates, &templates)
        try read(.glossary, &glossary)
        try read(.liveTranscription, &liveTranscription)
        try read(.stopMargin, &stopMargin)
        try read(.autoSummary, &autoSummary)
        try read(.engine, &engine)
        try read(.thinks, &thinks)
        try read(.openAIModel, &openAIModel)
        try read(.appKeyboard, &appKeyboard)
        serverURL = try fields.decodeIfPresent(URL.self, forKey: .serverURL)
        deviceID = try fields.decodeIfPresent(String.self, forKey: .deviceID)
    }
}

/// API キーと端末トークンの保管場所。
/// Swift Playground から動かすとキーチェーンを使えないことがあるので、その時はアプリの中のファイルに置く。
enum Keychain {
    enum Item: String {
        case openAIKey = "openai-key"
        case syncToken = "sync-token"
    }

    private static func attributes(_ item: Item) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "minutes", kSecAttrAccount: item.rawValue]
    }

    static func read(_ item: Item) -> String? {
        var query = attributes(item)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return try? String(contentsOf: file(item), encoding: .utf8)
        }
        return String(data: data, encoding: .utf8)
    }

    /// nil か空なら消す
    static func write(_ item: Item, _ value: String?) throws {
        SecItemDelete(attributes(item) as CFDictionary)
        try? FileManager.default.removeItem(at: file(item))
        guard let value, !value.isEmpty else { return }
        var query = attributes(item)
        query[kSecValueData] = Data(value.utf8)
        query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecMissingEntitlement { return try save(Data(value.utf8), to: file(item)) }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    /// ほかのアプリや「ファイル」からは見えない
    private static func file(_ item: Item) -> URL { .applicationSupportDirectory.appending(path: "Minutes/\(item.rawValue)") }

    private static func save(_ data: Data, to file: URL) throws {
        var file = file
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
    }
}
