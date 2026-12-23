import Foundation

/// 議事録の本文1行を、画面に出すために分けたもの
struct NoteLine: Equatable {
    enum Kind: Equatable {
        case text
        case heading
        case bullet
        case number(String)
        case check(Bool)
    }

    var kind = Kind.text
    var indent = 0
    var text: String
    /// 行に付いた [分:秒]
    var times: [Double] = []

    init(_ line: String) {
        let spaces = line.prefix { $0 == Character(" ") || $0 == Character("\t") || $0 == Character("　") }
        indent = min(spaces.reduce(0) { $0 + ($1 == Character(" ") ? 1 : 2) } / 2, 4)
        var rest = String(line.dropFirst(spaces.count))
        if let match = rest.prefixMatch(of: #/#{3,6}\s+/#) {
            kind = .heading
            rest.removeSubrange(match.range)
        } else if let match = rest.prefixMatch(of: #/[-*]\s*\[([ xX])\]\s*/#) {
            kind = .check(match.1 != " ")
            rest.removeSubrange(match.range)
        } else if let match = rest.prefixMatch(of: #/[-*]\s+|・\s*/#) {
            kind = .bullet
            rest.removeSubrange(match.range)
        } else if let match = rest.prefixMatch(of: #/([0-9]+)[.)]\s+/#) {
            kind = .number(String(match.1))
            rest.removeSubrange(match.range)
        }
        // 「（[09:00]）」のように、かっこで囲まれることがある
        rest = rest.replacing(#/[（(]((?:\s*[\[【［][0-9]{1,3}:[0-5][0-9][^\]】］]{0,10}[\]】］]\s*[、,]?)+)\s*[）)]/#) { String($0.1) }
        // 「[09:00]-[09:06]」や「[09:00-09:06]」と書かれた時は、始まりを使う。「【09:00】」や「【[09:00]】」と書かれることもある。
        let time = #/\s*[\[【［]{1,2}([0-9]{1,3}:[0-5][0-9])(?:\s*[-–〜~]\s*[0-9]{1,3}:[0-5][0-9])?[\]】］]{1,2}(?:\s*[-–〜~、,]\s*(?=[\[【［]))?/#
        times = rest.matches(of: time).compactMap { Clock.seconds($0.1) }
        text = rest.replacing(time, with: "").trimmingCharacters(in: .whitespaces)
    }
}
