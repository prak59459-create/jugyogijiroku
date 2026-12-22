import AVFoundation
import Testing
@testable import MinutesCore

@Suite struct BlackVideoTests {
    /// 音が入っていると、録音やほかのアプリの音に影響する
    @Test func isSilentVideo() async throws {
        let asset = AVURLAsset(url: try BlackVideo.file())
        let isPlayable = try await asset.load(.isPlayable)
        let duration = try await asset.load(.duration)
        let video = try await asset.loadTracks(withMediaType: .video), sound = try await asset.loadTracks(withMediaType: .audio)
        #expect(isPlayable)
        #expect(duration.seconds == 60)
        #expect(video.count == 1 && sound.isEmpty)
    }
}
