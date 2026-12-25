import Foundation
import MinutesEngine

/// 議事録の本文1行を、画面に出すために分けたもの。
/// 1 年分の議事録は何万行にもなるので、正規表現を使わずに読む（正規表現では、1 行に数ミリ秒かかった）。
public struct NoteLine: Equatable {
    public enum Kind: Equatable {
        case text
        case heading
        case bullet
        case number(String)
        case check(Bool)
    }

    public var kind = Kind.text
    public var indent = 0
    public var text: String
    /// 行に付いた [分:秒]
    public var times: [Double] = []

    public init(_ line: String) {
        let units = Array(line.utf16)
        var place = 0, width = 0
        while place < units.count, units[place] == 0x20 || units[place] == 0x09 || units[place] == 0x3000 {
            width += units[place] == 0x20 ? 1 : 2
            place += 1
        }
        indent = min(width / 2, 4)
        let start = NoteLine.kind(units, place)
        kind = start.kind
        let rest = LineReader.splitTimes(Array(units[start.end...]))
        text = String(decoding: rest.text, as: UTF16.self).trimmingCharacters(in: .whitespaces)
        times = rest.times
    }

    /// 太字の印（**）を除いた文。飾りを読まない所に出す時に使う。
    public var plain: String { text.replacingOccurrences(of: "**", with: "") }

    /// 行の初めの記号と、その次の場所
    private static func kind(_ units: [UInt16], _ start: Int) -> (kind: Kind, end: Int) {
        guard start < units.count else { return (.text, start) }
        var end = start
        switch units[start] {
        // ###
        case 0x23:
            while end < units.count, units[end] == 0x23 { end += 1 }
            let next = LineReader.skipSpaces(units, end)
            if (3...6).contains(end - start), next > end { return (.heading, next) }
        // - と *
        case 0x2D, 0x2A:
            let next = LineReader.skipSpaces(units, start + 1)
            // [ ] と [x]
            if next + 2 < units.count, units[next] == 0x5B, units[next + 2] == 0x5D {
                let mark = units[next + 1]
                if mark == 0x20 || mark == 0x78 || mark == 0x58 { return (.check(mark != 0x20), LineReader.skipSpaces(units, next + 3)) }
            }
            if next > start + 1 { return (.bullet, next) }
        // ・
        case 0x30FB:
            return (.bullet, LineReader.skipSpaces(units, start + 1))
        // 「1. 」と「1) 」
        case 0x30...0x39:
            while end < units.count, LineReader.isDigit(units[end]) { end += 1 }
            guard end < units.count, units[end] == 0x2E || units[end] == 0x29 else { break }
            let next = LineReader.skipSpaces(units, end + 1)
            if next > end + 1 { return (.number(String(decoding: units[start..<end], as: UTF16.self)), next) }
        default:
            break
        }
        return (.text, start)
    }
}

/// 行の中の、かっこで囲んだ時刻を読む。文字は UTF-16 の数で見る。
enum LineReader {
    /// 時刻を除いた文と、時刻（秒）。
    /// 「[09:00]-[09:06]」や「[09:00-09:06]」と書かれた時は、始まりを使う。「【09:00】」や「【[09:00]】」と書かれることもある。
    static func splitTimes(_ line: [UInt16]) -> (text: [UInt16], times: [Double]) {
        let units = unwrapped(line)
        var text: [UInt16] = [], times: [Double] = [], place = 0
        while place < units.count {
            guard isOpen(units[place]) else {
                text.append(units[place])
                place += 1
                continue
            }
            var inside = place
            while inside < units.count, isOpen(units[inside]) { inside += 1 }
            guard let time = clock(units, inside), let end = ending(units, time.end) else {
                text += units[place..<inside]
                place = inside
                continue
            }
            if inside - place > 2 { text += units[place..<(inside - 2)] } else { dropSpaces(&text) }
            times.append(time.seconds)
            place = end
        }
        return (text, times)
    }

    /// [12:34] のような時刻を、中の書き方が崩れていても除く
    static func withoutTimes(_ line: String) -> String {
        let units = Array(line.utf16)
        guard units.contains(where: isOpen) else { return line }
        var text: [UInt16] = [], place = 0
        while place < units.count {
            if isOpen(units[place]) {
                var close = place + 1
                while close < units.count, isDigit(units[close]) || units[close] == 0x3A || isDash(units[close]) || isSpace(units[close]) { close += 1 }
                if close > place + 1, close < units.count, isClose(units[close]) {
                    dropSpaces(&text)
                    place = close + 1
                    continue
                }
            }
            text.append(units[place])
            place += 1
        }
        return String(decoding: text, as: UTF16.self)
    }

    /// 「（[09:00]）」のように、時刻だけを囲んだかっこを外す
    private static func unwrapped(_ units: [UInt16]) -> [UInt16] {
        guard units.contains(where: isOpen), units.contains(where: { $0 == 0x28 || $0 == 0xFF08 }) else { return units }
        var result: [UInt16] = [], place = 0
        while place < units.count {
            if units[place] == 0x28 || units[place] == 0xFF08, let times = group(units, place + 1) {
                result += units[(place + 1)..<times.inside]
                place = times.end
            } else {
                result.append(units[place])
                place += 1
            }
        }
        return result
    }

    /// 時刻だけが続いて、かっこが閉じていれば、時刻の終わりと、かっこの次の場所
    private static func group(_ units: [UInt16], _ start: Int) -> (inside: Int, end: Int)? {
        var inside = start
        while true {
            let open = skipSpaces(units, inside)
            guard open < units.count, isOpen(units[open]), let time = clock(units, open + 1) else { break }
            // 「09:00-09:06」のような続き
            var close = time.end
            while close < units.count, !isClose(units[close]), close - time.end < 10 { close += 1 }
            guard close < units.count, isClose(units[close]) else { break }
            inside = skipSpaces(units, close + 1)
            if inside < units.count, isComma(units[inside]) { inside += 1 }
        }
        let end = skipSpaces(units, inside)
        guard inside > start, end < units.count, units[end] == 0x29 || units[end] == 0xFF09 else { return nil }
        return (inside, end + 1)
    }

    /// 「分:秒」が続いていれば、秒と、その次の場所
    private static func clock(_ units: [UInt16], _ start: Int) -> (seconds: Double, end: Int)? {
        var place = start, minutes = 0
        while place < units.count, place - start < 3, isDigit(units[place]) {
            minutes = minutes * 10 + Int(units[place]) - 0x30
            place += 1
        }
        guard place > start, place + 2 < units.count, units[place] == 0x3A, units[place + 1] <= 0x35, isDigit(units[place + 1]), isDigit(units[place + 2]) else { return nil }
        let seconds = (Int(units[place + 1]) - 0x30) * 10 + Int(units[place + 2]) - 0x30
        return (Double(minutes * 60 + seconds), place + 3)
    }

    /// 時刻の後の「-09:06」と、閉じるかっこと、次の時刻との間の記号の、次の場所
    private static func ending(_ units: [UInt16], _ start: Int) -> Int? {
        var place = start
        let dash = skipSpaces(units, place)
        if dash < units.count, isDash(units[dash]), let last = clock(units, skipSpaces(units, dash + 1)) { place = last.end }
        guard place < units.count, isClose(units[place]) else { return nil }
        place += 1
        if place < units.count, isClose(units[place]) { place += 1 }
        let mark = skipSpaces(units, place)
        if mark < units.count, isDash(units[mark]) || isComma(units[mark]) {
            let next = skipSpaces(units, mark + 1)
            if next < units.count, isOpen(units[next]) { return next }
        }
        return place
    }

    static func skipSpaces(_ units: [UInt16], _ start: Int) -> Int {
        var place = start
        while place < units.count, isSpace(units[place]) { place += 1 }
        return place
    }

    private static func dropSpaces(_ text: inout [UInt16]) {
        while let last = text.last, isSpace(last) { text.removeLast() }
    }

    static func isDigit(_ unit: UInt16) -> Bool { unit >= 0x30 && unit <= 0x39 }
    /// [ と 【 と ［
    private static func isOpen(_ unit: UInt16) -> Bool { unit == 0x5B || unit == 0x3010 || unit == 0xFF3B }
    /// ] と 】 と ］
    private static func isClose(_ unit: UInt16) -> Bool { unit == 0x5D || unit == 0x3011 || unit == 0xFF3D }
    /// - と – と 〜 と ~
    private static func isDash(_ unit: UInt16) -> Bool { unit == 0x2D || unit == 0x2013 || unit == 0x301C || unit == 0x7E }
    /// 、と ,
    private static func isComma(_ unit: UInt16) -> Bool { unit == 0x3001 || unit == 0x2C }

    private static func isSpace(_ unit: UInt16) -> Bool {
        if unit <= 0x20 { return unit == 0x20 || (unit >= 0x09 && unit <= 0x0D) }
        return unit == 0x3000 || unit == 0xA0 || unit == 0x85 || (unit >= 0x2000 && unit <= 0x200A) || unit == 0x2028 || unit == 0x2029 || unit == 0x202F
    }
}
