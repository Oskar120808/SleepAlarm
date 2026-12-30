import AlarmKit
import Observation
import UserNotifications

/// What iOS lets SleepAlarm do. Bluetooth isn't here, because iOS asks for that when the app first uses it.
@Observable
final class Permissions {
    private(set) var alarms = AlarmManager.AuthorizationState.notDetermined
    private(set) var notifications = UNAuthorizationStatus.notDetermined
    private(set) var errorText: String?

    /// Asks if that hasn't been answered yet. Only call this while the app is open: iOS can't show the question
    /// in the background.
    func askForAlarms() async {
        alarms = await AlarmClock.authorizationState()
        if alarms == .notDetermined {
            do {
                alarms = try await AlarmManager.shared.requestAuthorization()
                errorText = nil
            } catch {
                errorText = describe(error)
            }
        }
    }

    func askForNotifications() async {
        let center = UNUserNotificationCenter.current()
        notifications = await center.notificationSettings().authorizationStatus
        if notifications == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            notifications = await center.notificationSettings().authorizationStatus
        }
    }
}
