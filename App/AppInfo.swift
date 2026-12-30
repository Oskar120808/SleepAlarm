import UIKit

/// The numbers shown on screen and saved with every recording, so it's clear which build was running.
enum AppInfo {
    static var version: String { bundleValue("CFBundleShortVersionString") }
    static var build: String { bundleValue("CFBundleVersion") }
    static var iOSVersion: String { UIDevice.current.systemVersion }
    static var summary: String { "SleepAlarm \(version) (\(build)), iOS \(iOSVersion)" }

    private static func bundleValue(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "Unknown"
    }
}
