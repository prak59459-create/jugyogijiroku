import AVFoundation
import MinutesCore

/// 録音に使うマイク。iPad のマイクのほかに、AirPods や USB のマイクも選べる。
public struct Microphone: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let icon: String

    init(_ port: AVAudioSessionPortDescription) {
        id = port.uid
        name = port.portType == .builtInMic ? "iPad のマイク" : port.portName
        switch port.portType {
        case .builtInMic: icon = "ipad"
        case .bluetoothHFP, .bluetoothLE: icon = "airpods"
        case .headsetMic: icon = "headphones"
        case .usbAudio: icon = "cable.connector"
        default: icon = "mic"
        }
    }

    private static let key = "microphone"

    /// 利用者が選んだマイクの id。選んでいなければ nil で、iPad のマイクを使う。
    public static var chosen: String? {
        get { UserDefaults.standard.string(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// つながっているもの
    public static var all: [Microphone] { (AVAudioSession.sharedInstance().availableInputs ?? []).map { Microphone($0) } }
    /// 今、音が入ってくるもの
    public static var current: Microphone? { AVAudioSession.sharedInstance().currentRoute.inputs.first.map { Microphone($0) } }

    /// 録音できるようにする
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        // ほかのアプリが音を出しても録音が止まらないよう、混ぜて使う設定にする
        try session.setCategory(
            .playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetoothHFP, .bluetoothHighQualityRecording, .allowBluetoothA2DP])
        try? session.setPrefersNoInterruptionsFromSystemAlerts(true)
        // 電池のため、マイクの音をまとめて受け取る
        try? session.setPreferredIOBufferDuration(0.04)
        try session.setActive(true)
        choose()
    }

    static func deactivate() { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }

    /// 選んだマイクに切り替える。つながっていなければ iPad のマイクにする。
    /// AirPods をつないだだけで、机に置いた iPad のマイクから変わってしまわないようにする。
    public static func choose() {
        let session = AVAudioSession.sharedInstance(), ports = session.availableInputs ?? []
        let port = ports.first { $0.uid == chosen } ?? ports.first { $0.portType == .builtInMic }
        if let port, session.currentRoute.inputs.first?.uid != port.uid { try? session.setPreferredInput(port) }
    }
}
