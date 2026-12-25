import Foundation
import MinutesEngine

/// 失敗した後に、次にすること。画面では、失敗の説明の下にこのボタンを出す。
public enum NextStep: String, Codable, CaseIterable, Sendable {
    /// もう一度
    case again
    /// 軽くしたやり方を元に戻して、もう一度
    case forgive
    case models, openAIKey, groqKey, geminiKey, engine, storage, permission, folder, server
    /// 外の AI に送る文を見て、名前の見落としを確かめる
    case check

    public var label: String {
        switch self {
        case .again: "もう一度"
        case .forgive: "元のやり方で試す"
        case .models: "モデルを見る"
        case .openAIKey, .groqKey, .geminiKey: "API キーを入れる"
        case .engine: "ほかの AI で作る"
        case .storage: "空きを増やす"
        case .permission: "iPad の設定を開く"
        case .folder: "保存先を選ぶ"
        case .server: "つなぎ直す"
        case .check: "送る文を確かめる"
        }
    }

    /// 新しい版で増えたものを古い版で読んでも、授業の情報が読めなくならないようにする
    init(from decoder: Decoder) throws {
        self = NextStep(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .again
    }
}

/// 次に何をすればいいかが分かっている失敗
public protocol Guided: LocalizedError {
    public var step: NextStep? { get }
    /// メモリが足りなかった。軽いやり方に変えれば、進むかもしれない。
    public var isMemory: Bool { get }
}

extension Guided {
    public var isMemory: Bool { false }
}

/// 画面に出す、失敗の説明
public struct Trouble: Equatable {
    public var message: String
    public var step: NextStep?

    public init(_ message: String, step: NextStep? = nil) {
        self.message = message
        self.step = step
    }

    public init(_ error: any Error) { self.init(error.localizedDescription, step: (error as? any Guided)?.step) }
}
