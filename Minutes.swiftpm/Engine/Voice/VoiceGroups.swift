import Foundation

/// 声紋の似かたで、1 つの授業の発言を、話した人ごとに分ける
public enum VoiceGroups {
    /// 1 つの発言か、1 人分をまとめた声
    public struct Voice: Equatable, Sendable {
        /// 長さが 1 の声紋
        public var print: [Float]
        public var seconds: Double

        public init(print: [Float], seconds: Double) {
            self.print = print
            self.seconds = seconds
        }
    }

    public enum Speaker: Equatable, Sendable {
        case teacher
        /// 話し始めた順に 1 から付けた番号。先生ではないが、どの生徒か分からない時は nil。
        case student(Int?)
    }

    public struct Result: Equatable, Sendable {
        /// 発言ごとの、話した人。声が短すぎて分からない時は nil。
        public var speakers: [Speaker?] = []
        /// 0 が先生、n が生徒 n の声
        public var people: [Voice] = []

        public init(speakers: [Speaker?] = [], people: [Voice] = []) {
            self.speakers = speakers
            self.people = people
        }
    }

    // 次の値は、Common Voice の声を教室の響きと雑音で遠くした授業 24 回分で、間違いがいちばん少なかったもの

    /// 組の声の似かたがこれより低ければ、別の人とみなす
    private static let nearest: Float = 0.23
    /// 組を作るのに使う発言の、いちばん短い長さ（秒）
    private static let shortest = 0.7
    /// 発言を組に入れる時の、いちばん低い似かた
    private static let least: Float = 0.1
    /// 迷った時に、先生のほうへ寄せる分
    private static let lean: Float = 0.05
    /// 前の授業で覚えた先生の声と、同じ人だとみなす似かた
    public static let same: Float = 0.4

    /// voices は発言の順。声紋を作れなかった発言は nil。
    /// teacher は、前の授業で覚えた先生の声紋。なければ、いちばん長く話した人を先生とする。
    public static func sort(_ voices: [Voice?], teacher known: [Float]? = nil) -> Result {
        let heard = voices.indices.filter { voices[$0] != nil }
        let long = heard.filter { voices[$0]!.seconds >= shortest }
        guard !long.isEmpty else { return Result(speakers: voices.map { _ in nil }) }
        var groups = [Int?](repeating: nil, count: voices.count)
        for (index, group) in zip(long, cluster(long.map { voices[$0]! })) { groups[index] = group }
        let total = (groups.compactMap { $0 }.max() ?? 0) + 1

        func gather() -> [Voice] {
            var sums: [Int: Voice] = [:]
            for index in heard {
                guard let group = groups[index], let voice = voices[index] else { continue }
                sums[group] = join(sums[group], voice)
            }
            return (0..<total).map { sums[$0] ?? Voice(print: [], seconds: 0) }
        }

        var people = gather()
        let first = chooseTeacher(people, known: known)
        // 組の声と比べ直して、短い発言も入れる。組の声は、そのたびに作り直す。
        for _ in 0..<2 {
            let names = people.map { unit($0.print) }
            for index in heard {
                guard let voice = voices[index] else { continue }
                var best = -1, top = -Float.infinity
                for (group, name) in names.enumerated() where !name.isEmpty {
                    let near = similarity(voice.print, name) + (group == first ? lean : 0)
                    if near > top { (best, top) = (group, near) }
                }
                if top >= least { groups[index] = best } else if voice.seconds < shortest { groups[index] = nil }
            }
            people = gather()
        }
        return numbered(groups, people, teacher: first, heard: heard)
    }

    /// 似た声か。2 つとも長さが 1 の声紋。
    public static func similarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return -1 }
        return a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in MiniMath.dot(a.baseAddress!, b.baseAddress!, count: a.count) } }
    }

    /// 話した長さで重みを付けて合わせる。print は、長さを 1 にそろえていない和。
    public static func join(_ sum: Voice?, _ voice: Voice) -> Voice {
        guard let sum, sum.print.count == voice.print.count else {
            return Voice(print: scaled(voice.print, Float(voice.seconds)), seconds: voice.seconds)
        }
        var print = sum.print
        voice.print.withUnsafeBufferPointer { from in
            print.withUnsafeMutableBufferPointer { out in
                MiniVector.scaleAdd(from.baseAddress!, Float(voice.seconds), UnsafePointer(out.baseAddress!), out.baseAddress!, out.count)
            }
        }
        return Voice(print: print, seconds: sum.seconds + voice.seconds)
    }

    /// 長さを 1 にそろえる
    public static func unit(_ print: [Float]) -> [Float] {
        guard !print.isEmpty else { return [] }
        let length = print.withUnsafeBufferPointer { MiniMath.sumOfSquares($0.baseAddress!, count: $0.count) }.squareRoot()
        return scaled(print, 1 / max(length, 1e-9))
    }

    private static func scaled(_ print: [Float], _ scale: Float) -> [Float] {
        guard !print.isEmpty else { return [] }
        var result = print
        result.withUnsafeMutableBufferPointer { MiniVector.scale(UnsafePointer($0.baseAddress!), scale, $0.baseAddress!, $0.count) }
        return result
    }

    private static func chooseTeacher(_ people: [Voice], known: [Float]?) -> Int {
        if let known {
            let near = people.map { similarity(unit($0.print), known) }
            if let best = near.indices.max(by: { near[$0] < near[$1] }), near[best] >= same { return best }
        }
        return people.indices.max { people[$0].seconds < people[$1].seconds } ?? 0
    }

    /// 組の番号を、先生は 0、生徒は話し始めた順に変える
    private static func numbered(_ groups: [Int?], _ people: [Voice], teacher: Int, heard: [Int]) -> Result {
        var numbers = [teacher: 0], result = Result(speakers: groups.map { _ in nil })
        result.people = [Voice(print: unit(people[teacher].print), seconds: people[teacher].seconds)]
        for index in heard {
            guard let group = groups[index] else {
                result.speakers[index] = .student(nil)
                continue
            }
            if numbers[group] == nil {
                numbers[group] = numbers.count
                result.people.append(Voice(print: unit(people[group].print), seconds: people[group].seconds))
            }
            result.speakers[index] = group == teacher ? .teacher : .student(numbers[group])
        }
        return result
    }

    // MARK: 近い組から順に合わせる

    /// 声紋ごとの組の番号。組どうしの声の平均（長さで重みを付けたもの）が近い順に、nearest より遠くなるまで合わせていく。
    private static func cluster(_ voices: [Voice]) -> [Int] {
        let count = voices.count, size = voices[0].print.count
        let sums = HaasBuffer(count * size), units = HaasBuffer(count * size), turned = HaasBuffer(count * size), near = HaasBuffer(count * count)
        /// 合わせてなくなった組や、自分自身との似かた
        let never: Float = -9

        func normalize(_ row: Int) {
            let sum = sums.pointer + row * size
            let length = MiniMath.sumOfSquares(sum, count: size).squareRoot()
            MiniVector.scale(sum, 1 / max(length, 1e-9), units.pointer + row * size, size)
        }
        for (row, voice) in voices.enumerated() {
            voice.print.withUnsafeBufferPointer { MiniVector.scale($0.baseAddress!, Float(voice.seconds), sums.pointer + row * size, size) }
            normalize(row)
        }
        HaasMath.transpose(units.pointer, rows: count, columns: size, into: turned.pointer)
        HaasMath.multiply(units.pointer, turned.pointer, near.pointer, rows: count, inner: size, columns: count)
        HaasMath.fill(near.pointer, never, stride: count + 1, count)

        // 行ごとに、いちばん近い組を覚えておく
        var members = (0..<count).map { [$0] }
        var partners = [Int](repeating: 0, count: count), values = [Float](repeating: never, count: count)
        func look(_ row: Int) {
            let line = near.pointer + row * count
            partners[row] = HaasMath.indexOfMaximum(line, count)
            values[row] = line[partners[row]]
        }
        for row in 0..<count { look(row) }

        while true {
            let row = values.withUnsafeBufferPointer { HaasMath.indexOfMaximum($0.baseAddress!, count) }
            guard values[row] >= nearest else { break }
            let kept = min(row, partners[row]), gone = max(row, partners[row])
            members[kept] += members[gone]
            members[gone] = []
            MiniVector.add(sums.pointer + kept * size, sums.pointer + gone * size, sums.pointer + kept * size, size)
            normalize(kept)
            // なくなった組は、どこからも選ばれないようにする
            HaasMath.fill(near.pointer + gone * count, never, stride: 1, count)
            HaasMath.fill(near.pointer + gone, never, stride: count, count)
            values[gone] = never
            // 合わせた組と、残っている組との似かた
            let line = near.pointer + kept * count
            HaasMath.multiply(units.pointer, units.pointer + kept * size, line, rows: count, inner: size, columns: 1)
            for other in 0..<count where other == kept || members[other].isEmpty { line[other] = never }
            HaasMath.copy(line, stride: 1, into: near.pointer + kept, stride: count, rows: count, columns: 1)
            for other in 0..<count where !members[other].isEmpty {
                if other == kept || partners[other] == kept || partners[other] == gone {
                    look(other)
                } else if line[other] > values[other] {
                    (partners[other], values[other]) = (kept, line[other])
                }
            }
        }
        withExtendedLifetime((sums, units, turned, near)) {}
        var labels = [Int](repeating: 0, count: count), next = 0
        for group in members where !group.isEmpty {
            for member in group { labels[member] = next }
            next += 1
        }
        return labels
    }
}
