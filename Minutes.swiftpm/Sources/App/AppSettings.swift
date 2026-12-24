import Foundation
import Security

enum SummaryEngine: String, Codable, CaseIterable, Identifiable {
    case local, openAI, groq, gemini
    var id: String { rawValue }

    var label: String {
        switch self {
        case .local: "端末内"
        case .openAI: "OpenAI"
        case .groq: "Groq"
        case .gemini: "Gemini"
        }
    }

    /// API キーの置き場所。端末内の AI にはない。
    var key: Keychain.Item? {
        switch self {
        case .local: nil
        case .openAI: .openAIKey
        case .groq: .groqKey
        case .gemini: .geminiKey
        }
    }

    /// 使えるようにするために、次にすること
    var step: NextStep {
        switch self {
        case .local: .models
        case .openAI: .openAIKey
        case .groq: .groqKey
        case .gemini: .geminiKey
        }
    }
}

/// 議事録の文字の大きさ
enum NoteTextSize: String, Codable, CaseIterable, Identifiable {
    case small, standard, large, larger, largest

    var id: String { rawValue }
    var label: String {
        switch self {
        case .small: "小さい"
        case .standard: "ふつう"
        case .large: "大きい"
        case .larger: "もっと大きい"
        case .largest: "いちばん大きい"
        }
    }
}

/// 議事録の行の間
enum NoteLineGap: String, Codable, CaseIterable, Identifiable {
    case narrow, standard, wide

    var id: String { rawValue }
    var label: String {
        switch self {
        case .narrow: "せまい"
        case .standard: "ふつう"
        case .wide: "広い"
        }
    }

    /// 1 つの行の中で折り返した所の間
    var spacing: Double {
        switch self {
        case .narrow: 1
        case .standard: 4
        case .wide: 10
        }
    }

    /// 行の上と下
    var padding: Double {
        switch self {
        case .narrow: 3
        case .standard: 7
        case .wide: 13
        }
    }
}

struct AppSettings: Codable, Equatable {
    var timetable = Timetable()
    var templates = SubjectTemplate.standard
    var glossary = Glossary()

    /// 録音中にも文字起こしを表示する
    var liveTranscription = true
    /// 授業の後の文字起こしで、「えー」「あのー」などを見せない（文字起こしのモデルで聞いたものだけ）
    var omitsFillers = true
    /// 文字起こしのモデルで、短く区切ってもう 1 度聞き、聞き間違いを減らす
    var hearsTwice = true
    /// 文字起こしの後に、声の違いから、先生と生徒を分ける
    var tellsVoices = true
    /// 授業が終わってから録音を止めるまでの分
    var stopMargin = 3
    /// 時間割の授業が始まる時刻にすること
    var bell = Bell.Mode.ask
    /// 授業が早く終わったようなら、声がするまで録音を休む
    var restsWhenQuiet = true
    /// 録音の初めと終わりに入った、休み時間の会話を外す
    var omitsBreaks = true

    /// 録音が終わったら議事録まで自動で作る
    var autoSummary = true
    var engine = SummaryEngine.local
    /// 端末内で議事録を書くモデル
    var writer = WriterModel.bonsai
    /// 考えてから書く（LFM3 だけ）。遅いが、締切の日付や聞き間違いに強い。
    var thinks = true
    var openAIModel = OpenAIWriter.defaultModel
    var groqModel = GroqWriter.defaultModel
    var geminiModel = GeminiWriter.defaultModel
    /// 議事録の長さ。授業ごとにも変えられる。
    var minutesLength = MinutesLength.normal
    /// 議事録を書く AI への、自分の頼み方
    var minutesRequest = ""
    /// 同じ科目の前回の議事録とのつながりを書く
    var linksPrevious = true
    /// 宿題の締切を、前の日の夜と当日の朝に知らせる
    var notifiesDeadlines = false
    /// 学年が始まる月。前の学年の議事録は、一覧でしまっておく。
    var schoolYearMonth = 4
    /// ノートの紙の線。画面と印刷の両方。
    var ruling = Ruling.lines
    /// 印刷と PDF の紙
    var paper = PaperSize.a4
    /// ルーズリーフの穴の分、左を空けて印刷する
    var leavesHoles = false
    /// 議事録の文字の大きさと、行の間
    var noteSize = NoteTextSize.standard
    var lineGap = NoteLineGap.standard
    /// 常用漢字にない漢字の言葉に、ふりがなを付ける
    var showsReadings = false
    /// アプリを開く時に、Touch ID か Face ID、パスコードで確かめる
    var locksApp = false
    /// 外の AI に送る前に、送る文を見て、名前の見落としを確かめる
    var confirmsSending = false
    /// 名前を伏せた文字起こしをサーバーに送り、AI が全文を読めるようにする
    var sendsTranscripts = true
    /// アプリから使う、ほかの MCP サーバー
    var mcpServers: [ExternalServer] = []

    /// iPad のキーボードの代わりに、アプリの中のキーボードで打つ
    var appKeyboard = true

    /// 録音や処理の間、触らない時は画面を暗くする
    var dimsWhenIdle = true
    /// 文字起こしと議事録づくりを、充電している時だけ自動で進める
    var onlyWhileCharging = false
    /// 授業からこの日数がたったら、音声を消す。0 なら消さない。
    var audioDays = 0
    /// 1 日に新しく出すカードの数
    var newCards = 20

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
        try read(.omitsFillers, &omitsFillers)
        try read(.hearsTwice, &hearsTwice)
        try read(.tellsVoices, &tellsVoices)
        try read(.stopMargin, &stopMargin)
        try read(.bell, &bell)
        try read(.restsWhenQuiet, &restsWhenQuiet)
        try read(.omitsBreaks, &omitsBreaks)
        try read(.autoSummary, &autoSummary)
        try read(.engine, &engine)
        try read(.writer, &writer)
        try read(.thinks, &thinks)
        try read(.openAIModel, &openAIModel)
        try read(.groqModel, &groqModel)
        try read(.geminiModel, &geminiModel)
        try read(.minutesLength, &minutesLength)
        try read(.minutesRequest, &minutesRequest)
        try read(.linksPrevious, &linksPrevious)
        try read(.notifiesDeadlines, &notifiesDeadlines)
        try read(.schoolYearMonth, &schoolYearMonth)
        try read(.ruling, &ruling)
        try read(.paper, &paper)
        try read(.leavesHoles, &leavesHoles)
        try read(.noteSize, &noteSize)
        try read(.lineGap, &lineGap)
        try read(.showsReadings, &showsReadings)
        try read(.locksApp, &locksApp)
        try read(.confirmsSending, &confirmsSending)
        try read(.sendsTranscripts, &sendsTranscripts)
        try read(.mcpServers, &mcpServers)
        try read(.appKeyboard, &appKeyboard)
        try read(.dimsWhenIdle, &dimsWhenIdle)
        try read(.onlyWhileCharging, &onlyWhileCharging)
        try read(.audioDays, &audioDays)
        try read(.newCards, &newCards)
        serverURL = try fields.decodeIfPresent(URL.self, forKey: .serverURL)
        deviceID = try fields.decodeIfPresent(String.self, forKey: .deviceID)
    }
}

extension AppSettings {
    /// まだ変えていない項目を、前の設定から戻す
    mutating func fill(from old: AppSettings) {
        let standard = AppSettings()
        func take<T: Equatable>(_ item: WritableKeyPath<AppSettings, T>) {
            if self[keyPath: item] == standard[keyPath: item] { self[keyPath: item] = old[keyPath: item] }
        }
        take(\.timetable)
        take(\.templates)
        take(\.glossary)
        take(\.liveTranscription)
        take(\.omitsFillers)
        take(\.hearsTwice)
        take(\.tellsVoices)
        take(\.stopMargin)
        take(\.bell)
        take(\.restsWhenQuiet)
        take(\.omitsBreaks)
        take(\.autoSummary)
        take(\.engine)
        take(\.writer)
        take(\.thinks)
        take(\.openAIModel)
        take(\.groqModel)
        take(\.geminiModel)
        take(\.minutesLength)
        take(\.minutesRequest)
        take(\.linksPrevious)
        take(\.notifiesDeadlines)
        take(\.schoolYearMonth)
        take(\.ruling)
        take(\.paper)
        take(\.leavesHoles)
        take(\.noteSize)
        take(\.lineGap)
        take(\.showsReadings)
        take(\.locksApp)
        take(\.confirmsSending)
        take(\.sendsTranscripts)
        take(\.mcpServers)
        take(\.appKeyboard)
        take(\.dimsWhenIdle)
        take(\.onlyWhileCharging)
        take(\.audioDays)
        take(\.newCards)
        take(\.serverURL)
    }
}

/// API キーと端末トークンの保管場所。
/// Swift Playground から動かすとキーチェーンを使えないことがあるので、その時はアプリの中のファイルに置く。
enum Keychain {
    enum Item: String {
        case openAIKey = "openai-key"
        case groqKey = "groq-key"
        case geminiKey = "gemini-key"
        case syncToken = "sync-token"
        /// ほかの MCP サーバーの鍵（JSON）
        case mcpTokens = "mcp-tokens"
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
