import UIKit

/// The numbers shown on screen, so a test report can say exactly which build was running.
enum AppInfo {
    static var version: String { bundleValue("CFBundleShortVersionString") }
    static var build: String { bundleValue("CFBundleVersion") }
    static var iOSVersion: String { UIDevice.current.systemVersion }

    private static func bundleValue(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "Unknown"
    }
}
