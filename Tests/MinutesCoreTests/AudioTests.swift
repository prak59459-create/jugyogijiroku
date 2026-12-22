import AVFoundation
import Testing
@testable import MinutesCore

@Suite struct AudioTests {
    private let folder: TemporaryFolder

    init() throws { folder = try TemporaryFolder() }

    private func url(_ name: String) -> URL { folder.url.appending(path: name) }

    /// 落ちた時と同じく、閉じていないファイルが読めること
    @Test func readsUnfinishedRecording() throws {
        let recording = try RecordingFile(url: url("a.caf"))
        for second in 0..<12 { try recording.append(tone(seconds: 1, format: RecordingFile.format, from: Double(second))) }
        #expect(recording.seconds == 12)

        let file = try AVAudioFile(forReading: url("a.caf"))
        #expect(file.length == 12 * 16_000)
        #expect(file.fileFormat.sampleRate == 16_000 && file.fileFormat.channelCount == 1)
    }

    @Test func continuesAfterCrash() throws {
        var recording: RecordingFile? = try RecordingFile(url: url("a.caf"))
        try recording?.append(tone(seconds: 1, format: RecordingFile.format))
        recording = nil
        // 書きかけの1バイト
        let handle = try FileHandle(forWritingTo: url("a.caf"))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([7]))
        try handle.close()

        let next = try RecordingFile(url: url("a.caf"))
        #expect(next.seconds == 1)
        try next.append(tone(seconds: 2, format: RecordingFile.format, from: 1))
        try next.finish()

        let file = try AVAudioFile(forReading: url("a.caf"), commonFormat: .pcmFormatInt16, interleaved: true)
        #expect(file.length == 3 * 16_000)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8_192))
        var written: [Int16] = []
        while file.framePosition < file.length {
            try file.read(into: buffer)
            written += samples(buffer)
        }
        let expected = samples(tone(seconds: 3, format: RecordingFile.format))
        #expect(written.count == expected.count)
        let different = zip(written, expected).enumerated().first { abs(Int($0.element.0) - Int($0.element.1)) > 1 }
        #expect(different?.offset == nil, "\(String(describing: different))")
    }

    @Test func reopensFinishedRecording() throws {
        let recording = try RecordingFile(url: url("a.caf"))
        try recording.append(tone(seconds: 1, format: RecordingFile.format))
        try recording.finish()
        let next = try RecordingFile(url: url("a.caf"))
        try next.append(tone(seconds: 1, format: RecordingFile.format))
        try next.finish()
        #expect(try AVAudioFile(forReading: url("a.caf")).length == 2 * 16_000)
    }

    @Test func compressesRecording() throws {
        let recording = try RecordingFile(url: url("a.caf"))
        for second in 0..<20 { try recording.append(tone(seconds: 1, format: RecordingFile.format, from: Double(second))) }
        try recording.finish()
        try AudioEncoder.encode(url("a.caf"), to: url("a.m4a"))

        #expect(!FileManager.default.fileExists(atPath: url("a.caf").path))
        let file = try AVAudioFile(forReading: url("a.m4a"))
        #expect(abs(Double(file.length) / file.fileFormat.sampleRate - 20) < 0.5)
        let size = try #require(url("a.m4a").resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(size < 160_000)
    }

    /// 圧縮に失敗したら、元の録音を残すこと
    @Test func keepsRecordingWhenCompressionFails() throws {
        try Data("音声ではない".utf8).write(to: url("a.caf"))
        #expect(throws: (any Error).self) { try AudioEncoder.encode(url("a.caf"), to: url("a.m4a")) }
        #expect(FileManager.default.fileExists(atPath: url("a.caf").path))
        #expect(!FileManager.default.fileExists(atPath: url("a.m4a").path))
    }

    @Test(arguments: [(48_000.0, 1), (48_000.0, 2), (44_100.0, 2), (24_000.0, 1)])
    func convertsMicrophoneFormats(rate: Double, channels: Int) throws {
        let input = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: AVAudioChannelCount(channels), interleaved: false))
        let converter = try BufferConverter(from: input, to: RecordingFile.format)
        var frames = 0
        var peak = 0
        for index in 0..<100 {
            let result = try converter.convert(tone(seconds: 0.1, format: input, from: Double(index) * 0.1))
            frames += Int(result.frameLength)
            peak = samples(result).reduce(peak) { max($0, abs(Int($1))) }
        }
        // つなぎ目で音が欠けない
        #expect(abs(frames - 160_000) < 400)
        #expect((14_000...19_000).contains(peak))
    }

    @Test func readsFileInOtherFormat() throws {
        let recording = try RecordingFile(url: url("a.caf"))
        try recording.append(tone(seconds: 3, format: RecordingFile.format))
        try recording.finish()
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let reader = try AudioReader(url: url("a.caf"), format: format)
        var frames = 0
        while let buffer = reader.next() { frames += Int(buffer.frameLength) }
        #expect(reader.error == nil && reader.duration == 3)
        #expect(abs(frames - 144_000) < 1_200)
    }
}
