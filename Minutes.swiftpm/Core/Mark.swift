import Foundation
import MinutesEngine

/// 録音中に付けた印
public struct Mark: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case important, exam, homework, unclear

        public var label: String {
            switch self {
            case .important: "大事な所"
            case .exam: "テスト"
            case .homework: "宿題"
            case .unclear: "わからない"
            }
        }

        public var icon: String {
            switch self {
            case .important: "star.fill"
            case .exam: "pencil.and.list.clipboard"
            case .homework: "checklist"
            case .unclear: "questionmark"
            }
        }

        /// 新しい版で増えた種類を古い版で読んでも、授業の情報が読めなくならないようにする
        public init(from decoder: Decoder) throws {
            self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .important
        }
    }

    /// 録音の先頭からの秒数
    public var time: Double
    public var kind = Kind.important

    public init(_ time: Double, _ kind: Kind = .important) {
        self.time = time
        self.kind = kind
    }

    private enum CodingKeys: String, CodingKey {
        case time, kind
    }

    /// 種類がなかった頃は、時刻だけを書いていた
    public init(from decoder: Decoder) throws {
        if let time = try? decoder.singleValueContainer().decode(Double.self) {
            self.init(time)
        } else {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            self.init(try fields.decode(Double.self, forKey: .time), try fields.decode(Kind.self, forKey: .kind))
        }
    }

    public func encode(to encoder: Encoder) throws {
        if kind == .important {
            var value = encoder.singleValueContainer()
            try value.encode(time)
        } else {
            var fields = encoder.container(keyedBy: CodingKeys.self)
            try fields.encode(time, forKey: .time)
            try fields.encode(kind, forKey: .kind)
        }
    }
}
