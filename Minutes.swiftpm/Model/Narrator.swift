import AVFoundation
import MinutesCore
import Observation

/// 議事録を読み上げる
@MainActor @Observable
public final class Narrator: NSObject, AVSpeechSynthesizerDelegate {
    public private(set) var reading: String?
    public var rate: Float = AVSpeechUtteranceDefaultSpeechRate

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    public func read(_ minutes: Minutes) {
        stop()
        let utterance = AVSpeechUtterance(string: Narration.text(of: minutes))
        utterance.voice = AVSpeechSynthesisVoice(language: "ja-JP")
        utterance.rate = rate
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        reading = minutes.id
        synthesizer.speak(utterance)
    }

    /// 短い文を読み上げる
    public func say(_ text: String) {
        stop()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "ja-JP")
        utterance.rate = rate
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        reading = "answer"
        synthesizer.speak(utterance)
    }

    public func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        reading = nil
    }

    public nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.reading = nil }
    }
}
