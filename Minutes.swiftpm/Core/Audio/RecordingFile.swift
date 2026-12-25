import AVFoundation
import Foundation
import MinutesEngine

/// 録音中に書き足していくファイル。16kHz、モノラル、16bit の CAF。
/// CAF は音声の長さを「不明」のまま書けるので、アプリが落ちてもそこまでの音声が読める。
public final class RecordingFile {
    public static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    private static let headerSize: UInt64 = 68
    /// 音声の長さを書く位置
    private static let sizeOffset: UInt64 = 56
    private static let bytesPerFrame: UInt64 = 2

    private let handle: FileHandle
    public private(set) var frames: Int64
    private var unsynced = 0

    public var seconds: Double { Double(frames) / RecordingFile.format.sampleRate }

    /// すでにあるファイルなら、続きから書き足す
    public init(url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) {
            try RecordingFile.header.write(to: url, options: .atomic)
        }
        handle = try FileHandle(forUpdating: url)
        let size = try handle.seekToEnd()
        let count = size > RecordingFile.headerSize ? (size - RecordingFile.headerSize) / RecordingFile.bytesPerFrame : 0
        frames = Int64(count)
        // 書きかけの半端な1バイトを捨てる
        try handle.truncate(atOffset: RecordingFile.headerSize + count * RecordingFile.bytesPerFrame)
        try handle.seekToEnd()
    }

    public func append(_ buffer: AVAudioPCMBuffer) throws {
        guard let samples = buffer.int16ChannelData, buffer.frameLength > 0 else { return }
        let count = Int(buffer.frameLength)
        try handle.write(contentsOf: Data(bytes: samples[0], count: count * Int(RecordingFile.bytesPerFrame)))
        frames += Int64(count)
        unsynced += count
        // 電源が切れた時に失うのを5秒までにする
        if unsynced >= Int(RecordingFile.format.sampleRate) * 5 {
            try handle.synchronize()
            unsynced = 0
        }
    }

    /// 音声の長さを書き込んで閉じる
    public func finish() throws {
        try handle.synchronize()
        try handle.seek(toOffset: RecordingFile.sizeOffset)
        try handle.write(contentsOf: RecordingFile.bytes(Int64(4 + frames * Int64(RecordingFile.bytesPerFrame))))
        try handle.synchronize()
        try handle.close()
    }

    private static func bytes<T: FixedWidthInteger>(_ value: T) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private static var header: Data {
        var data = Data("caff".utf8) + bytes(UInt16(1)) + bytes(UInt16(0))
        data += Data("desc".utf8) + bytes(Int64(32))
        data += bytes(format.sampleRate.bitPattern) + Data("lpcm".utf8)
        data += bytes(UInt32(2))  // リトルエンディアンの整数
        for value in [2, 1, 1, 16] as [UInt32] { data += bytes(value) }  // 1パケットのバイト数、フレーム数、チャンネル数、ビット数
        data += Data("data".utf8) + bytes(Int64(-1)) + bytes(UInt32(0))
        return data
    }
}
