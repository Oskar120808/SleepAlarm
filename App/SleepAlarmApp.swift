import SwiftUI

@main
struct SleepAlarmApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(NightController.shared)
        }
    }
}

/// iOS can start the app in the background without showing it, for example when the band sends something
/// after iOS closed the app. That's why everything starts here and not in a view.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        NightController.shared.appLaunched()
        return true
    }
}
