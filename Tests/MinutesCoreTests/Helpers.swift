import AVFoundation
import Foundation
@testable import MinutesCore

func day(_ text: String) -> Day { Day(text)! }

func sample(_ name: String) throws -> String {
    try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Samples/\(name)"), encoding: .utf8)
}

/// 使い終わったら消えるフォルダ
final class TemporaryFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
}

func samples(_ buffer: AVAudioPCMBuffer) -> [Int16] {
    guard let data = buffer.int16ChannelData else { return [] }
    return Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
}

/// 440Hz の音
func tone(seconds: Double, format: AVAudioFormat, from start: Double = 0) -> AVAudioPCMBuffer {
    let count = Int(seconds * format.sampleRate)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
    buffer.frameLength = AVAudioFrameCount(count)
    for index in 0..<count {
        let value = sin((start + Double(index) / format.sampleRate) * 440 * 2 * .pi) * 0.5
        for channel in 0..<Int(format.channelCount) {
            if let samples = buffer.floatChannelData { samples[channel][index] = Float(value) }
            if let samples = buffer.int16ChannelData { samples[channel][index] = Int16(value * 32_767) }
        }
    }
    return buffer
}

/// 別のスレッドから届くものをためておく
final class Log<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Value] = []

    var values: [Value] { lock.withLock { stored } }
    func add(_ value: Value) { lock.withLock { stored.append(value) } }
}
