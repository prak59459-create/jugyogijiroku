import AVFoundation
import Foundation
import MinutesEngine

public enum AudioError: LocalizedError {
    case conversion
    case encoding

    public var errorDescription: String? {
        switch self {
        case .conversion: "音声の形式を変換できません。"
        case .encoding: "音声を圧縮できません。元の音声は残っています。"
        }
    }
}

/// 音声の標本化周波数や形式を変える。続けて渡すと、つなぎ目なく変換する。
public final class BufferConverter {
    public let input: AVAudioFormat
    public let output: AVAudioFormat
    private let converter: AVAudioConverter?

    public init(from input: AVAudioFormat, to output: AVAudioFormat) throws {
        self.input = input
        self.output = output
        if input == output {
            converter = nil
        } else {
            guard let converter = AVAudioConverter(from: input, to: output) else { throw AudioError.conversion }
            converter.downmix = true
            self.converter = converter
        }
    }

    private final class Source: @unchecked Sendable {
        var buffer: AVAudioPCMBuffer?
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
    }

    public func convert(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        guard let converter else { return buffer }
        let capacity = (Double(buffer.frameLength) * output.sampleRate / input.sampleRate).rounded(.up) + 64
        guard let result = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(capacity)) else { throw AudioError.conversion }
        let source = Source(buffer)
        var error: NSError?
        let status = converter.convert(to: result, error: &error) { _, status in
            guard let next = source.buffer else {
                status.pointee = .noDataNow
                return nil
            }
            source.buffer = nil
            status.pointee = .haveData
            return next
        }
        if status == .error { throw error ?? AudioError.conversion }
        return result
    }

    /// 変換の途中で残っている分を出し切る。この後は続きを渡せない。
    public func finish() throws -> AVAudioPCMBuffer? {
        guard let converter else { return nil }
        let capacity = 8192 * max(1, output.sampleRate / input.sampleRate).rounded(.up)
        guard let result = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(capacity)) else { throw AudioError.conversion }
        var error: NSError?
        let status = converter.convert(to: result, error: &error) { _, status in
            status.pointee = .endOfStream
            return nil
        }
        if status == .error { throw error ?? AudioError.conversion }
        return result.frameLength == 0 ? nil : result
    }
}

/// 音声ファイルを先頭から少しずつ読む
public final class AudioReader: @unchecked Sendable {
    public let duration: Double
    public private(set) var error: Error?
    private var isFinished = false
    private let file: AVAudioFile
    private let converter: BufferConverter

    public init(url: URL, format: AVAudioFormat) throws {
        file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true)
        duration = Double(file.length) / file.processingFormat.sampleRate
        converter = try BufferConverter(from: file.processingFormat, to: format)
    }

    /// 渡す形で数えて count 個目の音から読む。next を呼ぶ前に使う。
    public func skip(_ count: Int) {
        let place = Double(count) * file.processingFormat.sampleRate / converter.output.sampleRate
        file.framePosition = min(AVAudioFramePosition(place.rounded()), file.length)
    }

    /// 続きの音を、Float の並びで返す（モノラルの Float で読む時に使う）。終わりなら nil。
    public func samples() throws -> [Float]? {
        guard let buffer = next() else {
            if let error { throw error }
            return nil
        }
        guard let channels = buffer.floatChannelData else { throw AudioError.conversion }
        return Array(UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
    }

    /// 終わりか失敗なら nil。失敗した時は error に理由が入る。
    public func next() -> AVAudioPCMBuffer? {
        guard error == nil, !isFinished else { return nil }
        do {
            if file.framePosition < file.length {
                guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192) else { throw AudioError.conversion }
                try file.read(into: buffer)
                if buffer.frameLength > 0 { return try converter.convert(buffer) }
            }
            isFinished = true
            return try converter.finish()
        } catch {
            self.error = error
            return nil
        }
    }
}

/// 音声ファイルの中の、決まった範囲の音だけを読む（16kHz、モノラル）。範囲は、始まりが早い順に渡す。
final class AudioWindow {
    static let sampleRate = 16_000

    private let reader: AudioReader
    /// 読んだ音のうち、まだ使うかもしれない分と、その始まりの場所（標本の数）
    private var kept: [Float] = []
    private var position = 0
    private var isEnd = false

    init(url: URL) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(AudioWindow.sampleRate), channels: 1, interleaved: false) else {
            throw AudioError.conversion
        }
        reader = try AudioReader(url: url, format: format)
    }

    /// 録音の終わりを越える分は、短くなる
    func samples(_ range: Range<Int>) throws -> [Float] {
        while true {
            // 前の範囲との間の、使わない音は捨てる
            let unused = min(max(range.lowerBound - position, 0), kept.count)
            kept.removeFirst(unused)
            position += unused
            guard !isEnd, position + kept.count < range.upperBound else { break }
            guard let samples = try autoreleasepool(invoking: { try reader.samples() }) else {
                isEnd = true
                break
            }
            kept += samples
        }
        let first = max(range.lowerBound - position, 0), last = min(range.upperBound - position, kept.count)
        return first < last ? Array(kept[first..<last]) : []
    }
}
