import Foundation
import MinutesEngine

/// 議事録1件を Markdown のファイルにする。日付や科目は先頭の --- の間に書く。
enum MarkdownFile {
    static func text(for minutes: Minutes) -> String {
        var lines = ["---", "id: \(minutes.id)", "date: \(minutes.date)"]
        if let period = minutes.period { lines.append("period: \(period)") }
        lines.append("subject: \(quoted(minutes.subject))")
        lines.append("title: \(quoted(minutes.title))")
        if let conflictOf = minutes.conflictOf { lines.append("conflictOf: \(conflictOf)") }
        lines.append("---")
        return lines.joined(separator: "\n") + "\n\n" + minutes.body + "\n"
    }

    static func minutes(from text: String) -> Minutes? {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return nil }
        var fields: [String: String] = [:]
        for line in lines[1..<end] {
            guard let colon = line.firstIndex(of: Character(":")) else { continue }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            fields[String(line[..<colon])] = unquoted(value)
        }
        guard let id = fields["id"], !id.isEmpty, let date = fields["date"].flatMap({ Day($0) }) else { return nil }
        let body = lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .newlines)
        return Minutes(
            id: id, date: date, period: fields["period"].flatMap { Int($0) }, subject: fields["subject"] ?? "",
            title: fields["title"] ?? "", body: body, conflictOf: fields["conflictOf"])
    }

    /// ファイルアプリで見て中身が分かる名前。id の一部を付けて重複を防ぐ。
    static func name(for minutes: Minutes) -> String {
        let parts: [String?] = [minutes.date.description, minutes.period.map { "\($0)限" }, minutes.subject, String(minutes.id.prefix(8))]
        let name = parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "_")
        return name.replacing(#/[\/\\:*?"<>|\p{Cc}]/#, with: "・") + ".md"
    }

    // YAML は JSON の文字列をそのまま読めるので、他のアプリでも崩れない
    private static func quoted(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }

    private static func unquoted(_ text: String) -> String {
        guard text.hasPrefix("\"") else { return text }
        return (try? JSONDecoder().decode(String.self, from: Data(text.utf8))) ?? text
    }
}
