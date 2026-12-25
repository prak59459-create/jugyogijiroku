import AVFoundation
import Foundation
import MinutesCore
import UIKit
import WebKit

/// 録音や処理の間、自動ロックの時間が過ぎても画面が消えないようにする。画面が消えると、iPadOS がアプリを止める。
/// isIdleTimerDisabled は Swift Playground では効かないという報告があるので、見えない動画も流しておく。
/// 動画が流れている間も、iPadOS は画面を消さない。
/// それでも消えた iPad では、動画を画面と同じ大きさにし、次は、見えない Web ページからも頼む。
@MainActor
public enum KeepAwake {
    public enum Reason: Hashable {
        case recording, processing
        /// 自動で録音を始める授業を待っている
        case waiting
        /// 録音を切り取ったり合わせたりしている
        case editing
        /// 利用者が、AI の答えを待っている
        case asking
        /// 画面が消えないかを試している
        case trial
        /// 名前のモデルをダウンロードしている
        case model(String)
    }

    private static var reasons: Set<Reason> = []
    private static var timer: Timer?
    private static let video = VideoLoop()
    private static let page = WakePage()

    private static let key = "awakeLevel"
    public static let mostLevel = 2
    /// いくつのやり方を重ねて使うか
    public private(set) static var level: Int {
        get { min(UserDefaults.standard.integer(forKey: key), mostLevel) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// 自動ロックで画面が消えた時に呼び、次からのやり方を増やす
    static func strengthen() {
        guard level < mostLevel else { return }
        level += 1
        Journal.write("画面を消さないためのやり方を増やした: \(level)")
        video.stop()
        refresh()
    }

    public static var isOn: Bool { !reasons.isEmpty }
    /// 理由が変わった時に呼ぶ
    public static var onChange: () -> Void = {}

    public static func set(_ reason: Reason, _ isOn: Bool) {
        if isOn { reasons.insert(reason) } else { reasons.remove(reason) }
        refresh()
        onChange()
    }

    /// 裏に回った時や通話の後は効かなくなっていることがあるので、時々やり直す
    public static func refresh() {
        // 同じ値を入れても iPadOS には伝わらないので、いったん戻す
        UIApplication.shared.isIdleTimerDisabled = false
        UIApplication.shared.isIdleTimerDisabled = isOn
        if isOn { video.play(isWide: level > 0) } else { video.stop() }
        if isOn, level > 1 { page.open() } else { page.close() }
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

/// 画面が消えないように、Web ページの Screen Wake Lock で頼む。Safari の中の動画サイトなどが使うのと同じ仕組み。
@MainActor
private final class WakePage {
    private var view: WKWebView?

    func open() {
        guard let window = UIWindow.current else { return }
        if let view, view.window === window {
            view.evaluateJavaScript("keep()")
            return
        }
        close()
        let view = WKWebView(frame: CGRect(x: 0, y: window.bounds.height - 1, width: 1, height: 1))
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        window.addSubview(view)
        // 頼めるのは、https のページだけ
        view.loadHTMLString(WakePage.html, baseURL: URL(string: "https://localhost/"))
        self.view = view
    }

    func close() {
        view?.removeFromSuperview()
        view = nil
    }

    private static let html = """
        <!doctype html><body style="background:#000"><script>
        let lock = null
        async function keep() {
          if (lock && !lock.released) return
          try { lock = await navigator.wakeLock.request("screen") } catch (error) {}
        }
        document.addEventListener("visibilitychange", keep)
        setInterval(keep, 20000)
        keep()
        </script></body>
        """
}

/// 画面の隅の 1 ドットか、画面全体の裏側で、黒い動画を繰り返す
@MainActor
private final class VideoLoop {
    private let view = VideoView()
    private var looper: AVPlayerLooper?

    func play(isWide: Bool) {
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
            view.accessibilityElementsHidden = true
            if isWide {
                view.frame = window.bounds
                view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                // 隠れた動画では効かないかもしれないので、見えないくらい薄くして、いちばん手前に置く
                view.alpha = 0.011
            } else {
                view.frame = CGRect(x: 0, y: window.bounds.height - 1, width: 1, height: 1)
                view.autoresizingMask = .flexibleTopMargin
                view.alpha = 1
            }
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
    public static var current: UIWindow? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
        return windows.first { $0.isKeyWindow } ?? windows.first
    }
}
