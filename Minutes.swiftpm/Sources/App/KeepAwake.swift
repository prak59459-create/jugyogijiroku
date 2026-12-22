import UIKit

/// 録音や処理の間、画面が自動で消えないようにする。画面が消えると、iPadOS がアプリを止める。
@MainActor
enum KeepAwake {
    enum Reason {
        case recording, processing, model
    }

    private static var reasons: Set<Reason> = []

    static func set(_ reason: Reason, _ isOn: Bool) {
        if isOn { reasons.insert(reason) } else { reasons.remove(reason) }
        UIApplication.shared.isIdleTimerDisabled = !reasons.isEmpty
    }
}
