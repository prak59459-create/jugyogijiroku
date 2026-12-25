import AVFoundation
import MinutesCore
import MinutesEngine
import Observation

/// 録音の再生
@MainActor @Observable
public final class Player {
    public private(set) var lessonID: String?
    public private(set) var isPlaying = false
    public private(set) var time = 0.0
    public private(set) var duration = 0.0
    public var rate: Float = 1 {
        didSet { sound?.setRate(rate) }
    }
    /// 雑音を弱め、小さい声を大きくして流す
    public var isClear = UserDefaults.standard.bool(forKey: Player.clearKey) {
        didSet {
            guard isClear != oldValue else { return }
            UserDefaults.standard.set(isClear, forKey: Player.clearKey)
            change()
        }
    }

    /// 大事な所だけを聞く時の区間。全部を聞く時は空。
    private(set) var segments: [ClosedRange<Double>] = []

    private static let clearKey = "clearVoice"
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var sound: (any Sound)?
    @ObservationIgnored private var timer: Timer?

    public func load(_ lessonID: String, url: URL) throws {
        guard self.lessonID != lessonID else { return }
        unload()
        let sound = try make(url)
        self.sound = sound
        self.url = url
        self.lessonID = lessonID
        duration = sound.duration
    }

    private func make(_ url: URL) throws -> any Sound {
        let sound: any Sound = isClear ? try ClearSound(url) : try PlainSound(url)
        sound.setRate(rate)
        return sound
    }

    /// 流し方を変える。流している時は、同じ所から続ける。
    private func change() {
        guard let url else { return }
        let wasPlaying = isPlaying
        pause()
        guard let new = try? make(url) else { return }
        sound = new
        if wasPlaying { try? play() }
    }

    /// 区間だけを順に流す
    public func play(segments: [ClosedRange<Double>]) throws {
        guard let first = segments.first else { return }
        self.segments = segments
        try play(from: first.lowerBound)
    }

    public func unload() {
        segments = []
        pause()
        sound = nil
        url = nil
        lessonID = nil
        time = 0
        duration = 0
    }

    public func play(from start: Double? = nil) throws {
        guard let sound else { return }
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try AVAudioSession.sharedInstance().setActive(true)
        if let start { time = min(max(start, 0), duration) }
        // 最後まで聞いた後は、始めから
        if start == nil, time > duration - 0.3 { time = 0 }
        try sound.play(from: time)
        isPlaying = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    public func pause() {
        if let sound, isPlaying {
            time = min(sound.time, duration)
            sound.pause()
        }
        isPlaying = false
        timer?.invalidate()
        timer = nil
    }

    /// 利用者が動かした時は、大事な所だけを聞くのをやめる
    public func seek(to time: Double) {
        segments = []
        jump(to: time)
    }

    private func jump(to time: Double) {
        self.time = min(max(time, 0), duration)
        if isPlaying { try? sound?.play(from: self.time) }
    }

    func clearSegments() { segments = [] }

    private func tick() {
        guard let sound else { return }
        guard sound.isPlaying else { return pause() }
        time = min(sound.time, duration)
        // 区間の終わりまで来たら、次の区間へ移る
        guard let index = segments.firstIndex(where: { $0.contains(time) || $0.lowerBound > time }) else {
            if !segments.isEmpty {
                segments = []
                pause()
            }
            return
        }
        if segments[index].lowerBound > time + 0.3 { jump(to: segments[index].lowerBound) }
    }
}

/// 音を出す仕組み
@MainActor
private protocol Sound: AnyObject {
    var duration: Double { get }
    /// 今の位置（秒）
    var time: Double { get }
    var isPlaying: Bool { get }
    func setRate(_ rate: Float)
    /// 流している時に呼ぶと、その位置に移る
    func play(from time: Double) throws
    func pause()
}

/// 録音をそのまま流す
@MainActor
private final class PlainSound: Sound {
    private let player: AVAudioPlayer

    init(_ url: URL) throws {
        player = try AVAudioPlayer(contentsOf: url)
        player.enableRate = true
        player.prepareToPlay()
    }

    var duration: Double { player.duration }
    var time: Double { player.currentTime }
    var isPlaying: Bool { player.isPlaying }

    func setRate(_ rate: Float) { player.rate = rate }

    func play(from time: Double) throws {
        player.currentTime = min(time, player.duration)
        if !player.isPlaying { player.play() }
    }

    func pause() { player.pause() }
}

/// 声を聞きやすく直しながら流す。少しずつ読んで直し、できた分から順に流す。
@MainActor
private final class ClearSound: Sound {
    let duration: Double
    private let url: URL
    private let format: AVAudioFormat
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let speed = AVAudioUnitTimePitch()
    private var feeder: Feeder?
    /// 流し始めた位置と、最後に分かった位置
    private var start = 0.0, latest = 0.0

    init(_ url: URL) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: VoiceCleaner.rate, channels: 1) else { throw AudioError.conversion }
        self.url = url
        self.format = format
        duration = try AudioReader(url: url, format: format).duration
        engine.attach(node)
        engine.attach(speed)
        engine.connect(node, to: speed, format: format)
        engine.connect(speed, to: engine.mainMixerNode, format: format)
    }

    var time: Double {
        // イヤホンを抜いた時などに仕組みが止まると、位置が分からなくなる
        if let last = node.lastRenderTime, let played = node.playerTime(forNodeTime: last) {
            latest = start + max(Double(played.sampleTime) / played.sampleRate, 0)
        }
        return latest
    }

    /// 終わりまで流すか、通話などで止められたら false
    var isPlaying: Bool { engine.isRunning && node.isPlaying && feeder?.isOver == false }

    func setRate(_ rate: Float) { speed.rate = rate }

    func play(from time: Double) throws {
        pause()
        start = min(time, duration)
        latest = start
        let reader = try AudioReader(url: url, format: format)
        reader.skip(Int(start * format.sampleRate))
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
        let feeder = Feeder(reader, node: node)
        self.feeder = feeder
        feeder.begin()
        node.play()
    }

    func pause() {
        feeder?.stop()
        feeder = nil
        node.stop()
        engine.pause()
    }
}

/// 録音を読み、直し、流す順に並べることを、画面とは別に行う
private final class Feeder: @unchecked Sendable {
    /// 先に用意しておく数。1 つが半秒くらい。
    private static let ahead = 4

    private let queue = DispatchQueue(label: "clear-sound", qos: .userInitiated)
    private let reader: AudioReader
    private let node: AVAudioPlayerNode
    private let cleaner = VoiceCleaner()
    private let lock = NSLock()
    private var isStopped = false
    /// まだ流し終わっていない数
    private var waiting = 0
    private var isFinished = false

    init(_ reader: AudioReader, node: AVAudioPlayerNode) {
        self.reader = reader
        self.node = node
    }

    var isOver: Bool { lock.withLock { isFinished && waiting == 0 } }

    func begin() {
        queue.async { for _ in 0..<Feeder.ahead { self.add() } }
    }

    func stop() { lock.withLock { isStopped = true } }

    /// 次の半秒分を直して並べる
    private func add() {
        guard !lock.withLock({ isStopped || isFinished }) else { return }
        var samples: [Float] = [], isLast = false
        while samples.count < Int(VoiceCleaner.rate / 2) {
            guard let buffer = reader.next(), let data = buffer.floatChannelData?[0] else {
                isLast = true
                break
            }
            samples += cleaner.process(Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength))))
        }
        if let buffer = Feeder.buffer(samples, format: node.outputFormat(forBus: 0)) {
            lock.withLock { waiting += 1 }
            node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                guard let self else { return }
                self.lock.withLock { self.waiting -= 1 }
                self.queue.async { self.add() }
            }
        }
        if isLast { lock.withLock { isFinished = true } }
    }

    private static func buffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { data.update(from: $0.baseAddress!, count: samples.count) }
        return buffer
    }
}
