import MinutesEngine
import UIKit

/// 電池と温度。余裕がない時は録音だけを続ける。
@MainActor
enum PowerState {
    static var shouldSave: Bool { isLow || isHot }

    static var isLow: Bool {
        guard battery == .unplugged else { return false }
        return ProcessInfo.processInfo.isLowPowerModeEnabled || (0..<0.2).contains(UIDevice.current.batteryLevel)
    }

    static var isHot: Bool {
        ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical
    }

    static var isCharging: Bool { battery == .charging || battery == .full }

    private static var battery: UIDevice.BatteryState {
        UIDevice.current.isBatteryMonitoringEnabled = true
        return UIDevice.current.batteryState
    }

    /// これらが届いた時は、上の値が変わっているかもしれない
    static let changes: [Notification.Name] = [
        UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification,
        ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange,
    ]
}
