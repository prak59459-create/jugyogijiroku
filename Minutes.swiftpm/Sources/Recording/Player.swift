import AVFoundation
import Observation

/// 録音の再生
@MainActor @Observable
final class Player {
    private(set) var lessonID: String?
    private(set) var isPlaying = false
    private(set) var time = 0.0
    private(set) var duration = 0.0
    var rate: Float = 1 {
        didSet { player?.rate = rate }
    }

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var timer: Timer?

    func load(_ lessonID: String, url: URL) throws {
        guard self.lessonID != lessonID else { return }
        unload()
        let player = try AVAudioPlayer(contentsOf: url)
        player.enableRate = true
        player.rate = rate
        player.prepareToPlay()
        self.player = player
        self.lessonID = lessonID
        duration = player.duration
    }

    func unload() {
        pause()
        player = nil
        lessonID = nil
        time = 0
        duration = 0
    }

    func play(from start: Double? = nil) throws {
        guard let player else { return }
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try AVAudioSession.sharedInstance().setActive(true)
        if let start { seek(to: start) }
        isPlaying = player.play()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        timer?.invalidate()
        timer = nil
    }

    func seek(to time: Double) {
        guard let player else { return }
        player.currentTime = min(max(time, 0), player.duration)
        self.time = player.currentTime
    }

    private func tick() {
        guard let player else { return }
        time = player.currentTime
        if !player.isPlaying { pause() }
    }
}
