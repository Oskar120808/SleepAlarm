import UIKit

/// The numbers shown on screen and saved with every recording, so it's clear which build was running.
enum AppInfo {
    static var version: String { bundleValue("CFBundleShortVersionString") }
    static var build: String { bundleValue("CFBundleVersion") }
    static var iOSVersion: String { UIDevice.current.systemVersion }
    static var summary: String { "SleepAlarm \(version) (\(build)), iOS \(iOSVersion)" }

    /// Needs battery monitoring, which `NightController` turns on.
    static var power: String {
        let device = UIDevice.current
        let level = Int((device.batteryLevel * 100).rounded())
        let source = device.batteryState == .unplugged ? "unplugged" : "plugged in"
        let isSaving = ProcessInfo.processInfo.isLowPowerModeEnabled
        return "battery \(level)% \(source)\(isSaving ? ", Low Power Mode" : "")"
    }

    private static func bundleValue(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "Unknown"
    }
}
