import AVFoundation
import CoreMedia
import Foundation

/// 録音の始めと終わりを切り取る
public enum AudioTrimmer {
    /// 残した所を m4a にする。m4a なら、音をそのまま写すので、質は変わらない。
    public static func trim(_ source: URL, to range: ClosedRange<Double>, into target: URL) async throws {
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
        let preset = source.pathExtension.lowercased() == "m4a" ? AVAssetExportPresetPassthrough : AVAssetExportPresetAppleM4A
        guard let export = AVAssetExportSession(asset: AVURLAsset(url: source), presetName: preset) else { throw AudioError.encoding }
        export.timeRange = CMTimeRange(
            start: CMTime(seconds: range.lowerBound, preferredTimescale: 16_000), end: CMTime(seconds: range.upperBound, preferredTimescale: 16_000))
        try await export.export(to: target, as: .m4a)

        // 長さが合っていると確かめるまで、元の録音には手を付けない
        let result = try AVAudioFile(forReading: target)
        let seconds = Double(result.length) / result.processingFormat.sampleRate
        guard abs(seconds - (range.upperBound - range.lowerBound)) < 1 else { throw AudioError.encoding }
    }
}
