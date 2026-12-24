import Foundation
import Testing
@testable import MinutesCore

private let tests = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

/// 試験の録音の、決めた所の声紋
private struct Reference: Decodable {
    var file: Int
    var start: Double
    var seconds: Double
    var print: Data

    var values: [Float] { print.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }

    static func load(_ name: String) throws -> [Reference] {
        try JSONDecoder().decode([Reference].self, from: Data(contentsOf: tests.appending(path: "Fixtures/\(name).json")))
    }

    func samples(in sounds: [[Float]]) -> ArraySlice<Float> {
        let first = Int(start * 16000)
        return sounds[file - 1][first..<first + Int(seconds * 16000)]
    }
}

/// 16 ビット、16kHz、モノラルの WAV の中身
private func sound(_ number: Int) throws -> [Float] {
    let data = try Data(contentsOf: tests.appending(path: "Fixtures/speech-\(number).wav"))
    let start = try #require(data.range(of: Data("data".utf8))).upperBound + 4
    return stride(from: start, to: data.count - 1, by: 2).map { Float(Int16(bitPattern: UInt16(data[$0]) | UInt16(data[$0 + 1]) << 8)) / 32768 }
}

private func resource(_ name: String) -> URL {
    tests.deletingLastPathComponent().appending(path: "Minutes.swiftpm/Sources/Resources/\(name).gguf")
}

/// 声を追うためのモデルの計算が、もとの PyTorch の答えと同じになるか確かめる。
/// 正解は Tests/Fixtures/make_focus.py で作る。
struct FocusPrinterTests {
    @Test func printsMatch() throws {
        let printer = try FocusPrinter(url: resource("focus")), references = try Reference.load("focus"), sounds = try (1...3).map(sound)
        var prints: [[Float]] = []
        let time = try ContinuousClock().measure {
            for item in references { prints.append(try #require(try printer(item.samples(in: sounds)))) }
        }
        print("声を追うための声紋: \(references.reduce(0) { $0 + $1.seconds }) 秒の声に \(time)")
        for (item, print) in zip(references, prints) {
            #expect(print.count == FocusPrinter.size && abs(VoiceGroups.similarity(print, print) - 1) < 0.001)
            // 重みを 8 ビットにしたので、少しだけ違う
            let near = VoiceGroups.similarity(print, item.values)
            #expect(near > 0.995, "speech-\(item.file) の \(item.start) 秒から: \(near)")
        }
        // 短すぎる声は使わない
        let short = sounds[0][8000..<20000]
        #expect(try printer(short) == nil && printer([short, short]) == nil && printer([ArraySlice<Float>]()) == nil)
        // いくつかの声は、同じ重さで合わせる
        let last = references[2].samples(in: sounds)
        let average = try #require(try printer([short, last]))
        #expect(VoiceGroups.similarity(average, prints[2]) > 0.9999)
        #expect(throws: CancellationError.self) { try printer([last], checkpoint: { throw CancellationError() }) }
        #expect(throws: GGUFError.self) { try FocusPrinter(url: resource("voices")) }
    }
}

/// 声を見分けるモデルの計算が、もとの ONNX の答えと同じになるか確かめる。
/// 正解は Tests/Fixtures/make_voices.py で作る。
struct VoicePrinterTests {
    @Test func printsMatch() throws {
        let printer = try VoicePrinter(url: resource("voices")), references = try Reference.load("voices"), sounds = try (1...3).map(sound)
        let prints = HaasMath.map(references.count) { printer(references[$0].samples(in: sounds)) }
        for (item, print) in zip(references, prints) {
            let made = try #require(print)
            #expect(made.count == VoicePrinter.size && abs(VoiceGroups.similarity(made, made) - 1) < 0.001)
            // 一部の重みを 8 ビットにしたので、少しだけ違う
            let near = VoiceGroups.similarity(made, item.values)
            #expect(near > 0.99, "speech-\(item.file) の \(item.start) 秒から: \(near)")
        }
        // 短すぎる声は見分けない
        #expect(printer(sounds[0][8000..<15000]) == nil)
        // 続きの声や、もっと長い声を渡しても、見る長さまでしか使わない
        let long = try #require(printer(sounds[0][8000..<8000 + 5 * 16000])), first = try #require(prints[0])
        #expect(VoiceGroups.similarity(long, first) > 0.9999)
    }

    /// 本物の声 2 人分を、人ごとに分けられる
    @Test func tellsPeopleApart() throws {
        let voices = try Reference.load("voices").filter { $0.file < 3 }.map { VoiceGroups.Voice(print: $0.values, seconds: $0.seconds) }
        let result = VoiceGroups.sort(voices)
        // 1 番のファイルの人のほうが、長く話している
        #expect(result.speakers == [.teacher, .teacher, .student(1), .student(1), .teacher, .student(1)])
        #expect(result.people.map(\.seconds) == [7, 6.5])
        // 前の授業で覚えた先生が、いちばん長く話した人とは限らない
        let known = VoiceGroups.sort(voices, teacher: voices[3].print)
        #expect(known.speakers == [.student(1), .student(1), .teacher, .teacher, .student(1), .teacher])
        #expect(known.people.map(\.seconds) == [6.5, 7])
    }
}

/// 声紋をまねた数の列で、分け方を確かめる
struct VoiceGroupTests {
    private struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// people 番の人の声。同じ人どうしの似かたは 0.6 くらいになる。
    private func voice(_ person: Int, _ seconds: Double, _ random: inout Random) -> VoiceGroups.Voice {
        var own = Random(state: UInt64(person) &* 7919)
        let base = VoiceGroups.unit((0..<VoicePrinter.size).map { _ in Float.random(in: -1...1, using: &own) })
        let noise = VoiceGroups.unit((0..<VoicePrinter.size).map { _ in Float.random(in: -1...1, using: &random) })
        return VoiceGroups.Voice(print: VoiceGroups.unit(zip(base, noise).map { $0 + 0.8 * $1 }), seconds: seconds)
    }

    @Test func sortsLesson() {
        var random = Random(state: 1)
        // 1 番が先生。2 番と 3 番が生徒で、3 番が先に話す。
        let order = [1, 1, 3, 1, 2, 1, 1, 3, 1, 1, 2, 1, 1, 1, 3, 1]
        var voices: [VoiceGroups.Voice?] = order.map { voice($0, $0 == 1 ? 6 : 2, &random) }
        // 声紋を作れなかった発言と、短い返事
        voices.insert(nil, at: 4)
        voices.append(voice(2, 0.5, &random))
        let result = VoiceGroups.sort(voices)
        var expected: [VoiceGroups.Speaker?] = order.map { $0 == 1 ? .teacher : .student($0 == 3 ? 1 : 2) }
        expected.insert(nil, at: 4)
        expected.append(.student(2))
        #expect(result.speakers == expected)
        #expect(result.people.map(\.seconds) == [66, 6, 4.5])
        #expect(result.people.allSatisfy { abs(VoiceGroups.similarity($0.print, $0.print) - 1) < 0.001 })
    }

    @Test func usesKnownTeacher() {
        var random = Random(state: 2)
        // 発表が長く続いて、先生はあまり話していない
        let voices = [1, 2, 2, 2, 2, 1, 2].map { voice($0, 5, &random) }
        #expect(VoiceGroups.sort(voices).speakers.first == .student(1))
        let teacher = voice(1, 5, &random).print, stranger = voice(9, 5, &random).print
        #expect(VoiceGroups.sort(voices, teacher: teacher).speakers.first == .teacher)
        // 覚えた声がだれとも似ていなければ、いちばん長く話した人を先生とする
        #expect(VoiceGroups.sort(voices, teacher: stranger).speakers.first == .student(1))
    }

    @Test func survivesOddLessons() {
        var random = Random(state: 3)
        #expect(VoiceGroups.sort([]) == VoiceGroups.Result())
        #expect(VoiceGroups.sort([nil, nil]).speakers == [nil, nil])
        let short = voice(1, 0.5, &random), long = voice(1, 3, &random)
        #expect(VoiceGroups.sort([short]).speakers == [nil])
        #expect(VoiceGroups.sort([long]).speakers == [.teacher])
        // 何百もの発言でも、人数は増えない
        let many = (0..<600).map { voice($0 % 5 == 0 ? 2 : 1, 3, &random) }
        let result = VoiceGroups.sort(many)
        #expect(result.people.count == 2 && result.speakers.enumerated().allSatisfy { $1 == ($0 % 5 == 0 ? .student(1) : .teacher) })
    }
}
