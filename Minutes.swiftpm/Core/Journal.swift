import Foundation

/// うまく動かない時に調べるための、動作の記録。授業の中身、題名、名前、鍵は書かない。
public final class Journal: @unchecked Sendable {
    public static let shared = Journal()

    private let queue = DispatchQueue(label: "journal", qos: .utility)
    private var file: URL?
    /// これより大きくなったら、古い半分を捨てる
    private let limit: Int

    init(file: URL? = nil, limit: Int = 200_000) {
        self.file = file
        self.limit = limit
    }

    public func open(_ file: URL) { queue.async { self.file = file } }

    public static func write(_ text: String) { shared.write(text) }

    public func write(_ text: String, at date: Date = Date()) {
        queue.async { [self] in
            guard let file else { return }
            let line = Data("\(Journal.time(date)) \(text.replacingOccurrences(of: "\n", with: " "))\n".utf8)
            if let handle = try? FileHandle(forWritingTo: file) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: line)
            } else {
                try? line.write(to: file)
            }
            trim(file)
        }
    }

    public static func time(_ date: Date) -> String {
        let parts = Day.calendar.dateComponents([.hour, .minute, .second], from: date)
        return "\(Day(date)) " + String(format: "%02d:%02d:%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    private func trim(_ file: URL) {
        guard let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int, size > limit,
              let data = try? Data(contentsOf: file) else { return }
        let rest = data.suffix(limit / 2)
        // 途中で切れた行は捨てる
        let start = rest.firstIndex(of: 0x0A).map { rest.index(after: $0) } ?? rest.startIndex
        try? Data(rest[start...]).write(to: file, options: .atomic)
    }

    public var text: String {
        queue.sync { file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" }
    }
}
