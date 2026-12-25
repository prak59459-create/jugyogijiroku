import AudioToolbox
import AVFAudio
import Foundation
import MinutesCore
import MinutesEngine
import Observation

/// iPad を置く場所ごとに 10 秒ずつ録り、声がどれくらい聞き取れるかを比べる
@MainActor @Observable
public final class PlacementTest {
    public enum State: Equatable {
        case idle
        /// 録り始めるまでの秒数
        case waiting(Int)
        /// 録り終わるまでの秒数
        case recording(Int)
        case measuring
    }

    public static let places = ["机の横", "机の上", "机の中", "かばんの中"]
    public static let seconds = 10
    /// 音の大きさを測る細かさ（秒）。点数は、この細かさで測って決めた。
    private static let step = 0.085
    private static let key = "placement"

    public private(set) var state = State.idle
    /// 試している場所
    public private(set) var place: String?
    /// 場所ごとの、いちばん新しい結果
    private(set) var scores: [PlacementScore]
    public private(set) var problem: String?

    @ObservationIgnored private unowned let model: AppModel
    @ObservationIgnored private var task: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model
        scores = UserDefaults.standard.data(forKey: PlacementTest.key).flatMap { try? JSONDecoder().decode([PlacementScore].self, from: $0) } ?? []
    }

    public func score(of place: String) -> PlacementScore? { scores.first { $0.place == place } }

    /// 2 か所より多く試した時の、いちばんよく聞こえる場所
    public var best: String? { scores.count > 1 ? scores.max { $0.points < $1.points }?.place : nil }

    /// delay は、iPad を置いて離れるまでに待つ秒数
    public func start(_ place: String, after delay: Int) {
        guard state == .idle else { return }
        guard !model.recorder.isActive else {
            problem = RecorderError.busy.localizedDescription
            return
        }
        problem = nil
        self.place = place
        state = .waiting(delay)
        model.player.unload()
        task = Task {
            do {
                try await measure(place, after: delay)
            } catch {
                if !(error is CancellationError) { problem = error.localizedDescription }
            }
            state = .idle
            self.place = nil
            task = nil
        }
    }

    public func stop() { task?.cancel() }

    private func measure(_ place: String, after delay: Int) async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw RecorderError.denied }
        for left in stride(from: delay, to: 0, by: -1) {
            state = .waiting(left)
            try await Task.sleep(for: .seconds(1))
        }
        let file = URL.temporaryDirectory.appending(path: "placement-\(UUID().uuidString).caf"), step = PlacementTest.step
        defer { try? FileManager.default.removeItem(at: file) }
        let seconds = try await record(to: file)
        state = .measuring
        let levels = try await Task.detached(priority: .userInitiated) { try Loudness.levels(of: file, every: step) }.value
        // 文字にできなくても、音の大きさだけで点数を付ける
        let heard = try? await model.processor.hear(file, seconds: seconds)
        try Task.checkCancellation()
        let score = PlacementScore(place: place, levels: levels, length: step, heard: heard)
        scores.removeAll { $0.place == place }
        scores.append(score)
        if let data = try? JSONEncoder().encode(scores) { UserDefaults.standard.set(data, forKey: PlacementTest.key) }
        Journal.write("置き場所テスト: \(score.points)点（差 \(Int(score.difference))dB）")
    }

    /// 録った長さ（秒）を返す。始まりと終わりは、離れていても分かるように音で知らせる。
    private func record(to file: URL) async throws -> Double {
        try Microphone.activate()
        defer { Microphone.deactivate() }
        let capture = try AudioCapture(url: file, onChunk: { _ in }, onFailure: { _ in })
        defer { capture.stop() }
        state = .recording(PlacementTest.seconds)
        PlacementTest.ring(1113)
        // 知らせる音が録音に入らないようにする
        try await Task.sleep(for: .milliseconds(700))
        try capture.start()
        for left in stride(from: PlacementTest.seconds, to: 0, by: -1) {
            state = .recording(left)
            try await Task.sleep(for: .seconds(1))
        }
        let seconds = try capture.finish()
        PlacementTest.ring(1114)
        // 鳴り終わるまで、音の仕組みを止めない
        try? await Task.sleep(for: .milliseconds(500))
        return seconds
    }

    /// iPadOS に入っている、録音の始まり（1113）と終わり（1114）の音
    private static func ring(_ sound: SystemSoundID) { AudioServicesPlaySystemSound(sound) }
}
