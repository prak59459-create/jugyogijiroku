import AVFoundation
import Foundation

public enum AudioEncoder {
    /// 録音を AAC に圧縮する（1時間で30MB以下）。長さが揃っていると確かめるまで、元の録音は消さない。
    public static func encode(_ source: URL, to destination: URL) throws {
        let temporary = destination.deletingLastPathComponent().appending(path: "encoding.m4a")
        if FileManager.default.fileExists(atPath: temporary.path) { try FileManager.default.removeItem(at: temporary) }

        let input = try AVAudioFile(forReading: source, commonFormat: .pcmFormatInt16, interleaved: true)
        try write(input, to: temporary)

        let result = try AVAudioFile(forReading: temporary)
        let expected = Double(input.length) / input.processingFormat.sampleRate
        let actual = Double(result.length) / result.processingFormat.sampleRate
        guard abs(actual - expected) < 0.5 else { throw AudioError.encoding }

        if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
        try FileManager.default.moveItem(at: temporary, to: destination)
        try FileManager.default.removeItem(at: source)
    }

    /// 圧縮した後の 1 秒あたりのビット数。32kbps では文字起こしの間違いが 2 割ほど増えるので、使える中で 64kbps に近いものにする。
    static func bitRate(for input: AVAudioFormat) -> Int {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: input.sampleRate, AVNumberOfChannelsKey: 1]
        let rates = AVAudioFormat(settings: settings).flatMap { AVAudioConverter(from: input, to: $0)?.applicableEncodeBitRates } ?? []
        return rates.map(\.intValue).filter { $0 <= 64_000 }.max() ?? 32_000
    }

    private static func write(_ input: AVAudioFile, to url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: input.processingFormat.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: bitRate(for: input.processingFormat),
        ]
        let output = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        defer { output.close() }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 65_536) else { throw AudioError.encoding }
        while input.framePosition < input.length {
            try input.read(into: buffer)
            if buffer.frameLength == 0 { break }
            try output.write(from: buffer)
        }
    }
}
