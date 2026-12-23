import AVFoundation
import Foundation

enum AudioError: LocalizedError {
    case conversion
    case encoding

    var errorDescription: String? {
        switch self {
        case .conversion: "音声の形式を変換できません。"
        case .encoding: "音声を圧縮できません。元の音声は残っています。"
        }
    }
}

/// 音声の標本化周波数や形式を変える。続けて渡すと、つなぎ目なく変換する。
final class BufferConverter {
    let input: AVAudioFormat
    let output: AVAudioFormat
    private let converter: AVAudioConverter?

    init(from input: AVAudioFormat, to output: AVAudioFormat) throws {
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

    func convert(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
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
    func finish() throws -> AVAudioPCMBuffer? {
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
final class AudioReader: @unchecked Sendable {
    let duration: Double
    private(set) var error: Error?
    private var isFinished = false
    private let file: AVAudioFile
    private let converter: BufferConverter

    init(url: URL, format: AVAudioFormat) throws {
        file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true)
        duration = Double(file.length) / file.processingFormat.sampleRate
        converter = try BufferConverter(from: file.processingFormat, to: format)
    }

    /// 渡す形で数えて count 個目の音から読む。next を呼ぶ前に使う。
    func skip(_ count: Int) {
        let place = Double(count) * file.processingFormat.sampleRate / converter.output.sampleRate
        file.framePosition = min(AVAudioFramePosition(place.rounded()), file.length)
    }

    /// 終わりか失敗なら nil。失敗した時は error に理由が入る。
    func next() -> AVAudioPCMBuffer? {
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
