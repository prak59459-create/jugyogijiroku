import AVFoundation
import MinutesCore
import MinutesEngine

enum RecorderError: Guided {
    case busy
    case denied
    case noMicrophone
    case noSpace

    var errorDescription: String? {
        switch self {
        case .busy: "すでに録音中です。"
        case .denied: "マイクの使用が許可されていません。設定アプリで許可してください。"
        case .noMicrophone: "マイクが使えません。ほかのアプリの通話などを終えてください。"
        case .noSpace: "空き容量が足りません。300MB以上あけてください。"
        }
    }

    var step: NextStep? {
        switch self {
        case .busy, .noMicrophone: nil
        case .denied: .permission
        case .noSpace: .storage
        }
    }
}

/// マイクの音をファイルに書き続ける。画面や文字起こしが遅れても録音には影響しない。
final class AudioCapture: @unchecked Sendable {
    struct Chunk: @unchecked Sendable {
        var buffer: AVAudioPCMBuffer
        /// 録音の先頭からのフレーム数
        var start: Int64
        /// 画面に出す大きさ。0 から 1。
        var level: Float
        /// 声が入っているかを調べるための大きさ（dB）
        var decibels: Float
        /// 休んでいる間の音は、ファイルに書いていない
        var isWritten: Bool
        /// 休んでいる間に取っておいた音を、後から書いた時は false
        var isNew: Bool

        /// 秒数
        var length: Double { Double(buffer.frameLength) / RecordingFile.format.sampleRate }
        var end: Double { Double(start + Int64(buffer.frameLength)) / RecordingFile.format.sampleRate }
    }

    /// 休んでいる間に、どれだけ前の音まで取っておくか（秒）
    private static let memory = 8.0

    /// 始めるたびに作り直す。止めている間にマイクの形式が変わると、前のエンジンのままでは始める時に落ちることがある。
    private(set) var engine: AVAudioEngine?
    private let file: RecordingFile
    private let queue = DispatchQueue(label: "recording", qos: .userInitiated)
    private let onChunk: @Sendable (Chunk) -> Void
    private let onFailure: @Sendable (Error) -> Void
    /// マイクの音を受け取るスレッドだけが使う
    private var converter: BufferConverter?
    /// 休んでいるかどうかと、その間に取っておいた音。queue の中だけで使う。
    private var isResting = false
    private var kept: [AVAudioPCMBuffer] = []

    init(url: URL, onChunk: @escaping @Sendable (Chunk) -> Void, onFailure: @escaping @Sendable (Error) -> Void) throws {
        file = try RecordingFile(url: url)
        self.onChunk = onChunk
        self.onFailure = onFailure
    }

    var seconds: Double { queue.sync { file.seconds } }

    func start() throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noMicrophone }
        converter = nil
        input.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] buffer, _ in self?.receive(buffer) }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        self.engine = engine
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    /// 書き込みを終え、録音の長さを返す
    func finish() throws -> Double {
        stop()
        return try queue.sync {
            try file.finish()
            return file.seconds
        }
    }

    private func receive(_ buffer: AVAudioPCMBuffer) {
        do {
            // イヤホンの抜き差しなどで形式が変わることがある
            if converter?.input != buffer.format { converter = try BufferConverter(from: buffer.format, to: RecordingFile.format) }
            guard let converted = try converter?.convert(buffer), converted.frameLength > 0 else { return }
            queue.async { [self] in
                if isResting { keep(converted) } else { write(converted) }
            }
        } catch {
            onFailure(error)
        }
    }

    private func write(_ buffer: AVAudioPCMBuffer, isNew: Bool = true) {
        let start = file.frames
        do {
            try file.append(buffer)
            onChunk(chunk(buffer, start: start, isWritten: true, isNew: isNew))
        } catch {
            onFailure(error)
        }
    }

    private func chunk(_ buffer: AVAudioPCMBuffer, start: Int64, isWritten: Bool, isNew: Bool) -> Chunk {
        Chunk(
            buffer: buffer, start: start, level: AudioCapture.level(of: buffer), decibels: SoundLevel.decibels(of: buffer),
            isWritten: isWritten, isNew: isNew)
    }

    // MARK: 休む

    /// 書くのを休む。音は聞き続ける。
    func rest() {
        queue.async { [self] in isResting = true }
    }

    /// 続きを書く。writesKept なら、取っておいた少し前の音から書く。
    func wake(writesKept: Bool) {
        queue.async { [self] in
            isResting = false
            let old = kept
            kept = []
            if writesKept { for buffer in old { write(buffer, isNew: false) } }
        }
    }

    private func keep(_ buffer: AVAudioPCMBuffer) {
        kept.append(buffer)
        let limit = Int(AudioCapture.memory * RecordingFile.format.sampleRate)
        while let first = kept.first, kept.reduce(0, { $0 + Int($1.frameLength) }) - Int(first.frameLength) >= limit { kept.removeFirst() }
        onChunk(chunk(buffer, start: file.frames, isWritten: false, isNew: true))
    }

    /// 音の大きさ。-50dB を 0、0dB を 1 とする。
    private static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.int16ChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) {
            let sample = Float(samples[index]) / 32_768
            sum += sample * sample
        }
        let decibels = 10 * log10(max(sum / Float(buffer.frameLength), 1e-10))
        return min(max((decibels + 50) / 50, 0), 1)
    }
}
