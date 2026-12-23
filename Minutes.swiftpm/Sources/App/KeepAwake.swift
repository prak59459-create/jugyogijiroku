import AVFoundation
import Foundation
import UIKit

/// 録音や処理の間、自動ロックの時間が過ぎても画面が消えないようにする。画面が消えると、iPadOS がアプリを止める。
/// isIdleTimerDisabled は Swift Playground では効かないという報告があるので、見えない動画も流しておく。
/// 動画が流れている間も、iPadOS は画面を消さない。
@MainActor
enum KeepAwake {
    enum Reason: Hashable {
        case recording, processing
        /// 名前のモデルをダウンロードしている
        case model(String)
    }

    private static var reasons: Set<Reason> = []
    private static var timer: Timer?
    private static let video = VideoLoop()

    static var isOn: Bool { !reasons.isEmpty }
    /// 理由が変わった時に呼ぶ
    static var onChange: () -> Void = {}

    static func set(_ reason: Reason, _ isOn: Bool) {
        if isOn { reasons.insert(reason) } else { reasons.remove(reason) }
        refresh()
        onChange()
    }

    /// 裏に回った時や通話の後は効かなくなっていることがあるので、時々やり直す
    static func refresh() {
        // 同じ値を入れても iPadOS には伝わらないので、いったん戻す
        UIApplication.shared.isIdleTimerDisabled = false
        UIApplication.shared.isIdleTimerDisabled = isOn
        if isOn { video.play() } else { video.stop() }
        if isOn, timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in MainActor.assumeIsolated { KeepAwake.refresh() } }
        } else if !isOn {
            timer?.invalidate()
            timer = nil
        }
    }

    /// 画面を覆う幕を出した後に呼ぶ。隠れた動画では、画面を消さない効き目がなくなるかもしれない。
    static func bringToFront() { video.bringToFront() }
}

/// 画面の隅の 1 ドットで、黒い動画を繰り返す
@MainActor
private final class VideoLoop {
    private let view = VideoView()
    private var looper: AVPlayerLooper?

    func play() {
        guard let window = UIWindow.current else { return }
        // 音と動画の仕組みが作り直されると、前のものは動かない
        if looper?.status == .failed || view.player?.status == .failed { stop() }
        if looper == nil, let file = try? BlackVideo.file() {
            // 初めの設定のまま流すと、ほかのアプリの音楽が止まることがある
            let session = AVAudioSession.sharedInstance()
            if session.category == .soloAmbient { try? session.setCategory(.ambient) }
            let player = AVQueuePlayer()
            player.isMuted = true
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = true
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: file))
            view.player = player
        }
        if view.superview !== window {
            view.isUserInteractionEnabled = false
            view.frame = CGRect(x: 0, y: window.bounds.height - 1, width: 1, height: 1)
            view.autoresizingMask = .flexibleTopMargin
            window.addSubview(view)
        }
        view.player?.play()
    }

    func bringToFront() { view.superview?.bringSubviewToFront(view) }

    func stop() {
        view.player?.pause()
        view.player = nil
        looper = nil
        view.removeFromSuperview()
    }
}

private final class VideoView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var player: AVPlayer? {
        get { (layer as? AVPlayerLayer)?.player }
        set { (layer as? AVPlayerLayer)?.player = newValue }
    }
}

extension UIWindow {
    /// アプリの画面
    static var current: UIWindow? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
        return windows.first { $0.isKeyWindow } ?? windows.first
    }
}
