import SleepCore
import UserNotifications

/// The notification that comes with the backup sound, so it can be stopped from the Lock Screen.
enum BackupNotification {
    fileprivate nonisolated static let id = "backup"
    fileprivate nonisolated static let stopAction = "stop"

    private static let receiver = NotificationReceiver()

    /// Has to run every time the app starts, before iOS hands over a tap on Stop.
    static func prepare() {
        let stop = UNNotificationAction(identifier: stopAction, title: "Stop")
        let category = UNNotificationCategory(identifier: id, actions: [stop], intentIdentifiers: [])
        let center = UNUserNotificationCenter.current()
        center.setNotificationCategories([category])
        center.delegate = receiver
    }

    static func show(_ reason: NightRecord.BackupReason) {
        let content = UNMutableNotificationContent()
        content.title = "Time to wake up"
        content.body = reason == .ignored
            ? "Nobody has stopped the alarm, so SleepAlarm plays its own sound too. Hold this to stop both."
            : "The alarm isn't ringing, so SleepAlarm plays its own sound. Hold this to stop it."
        content.categoryIdentifier = id
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    static func remove() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }
}

/// iOS doesn't promise to call this on the main thread, so it hands everything over to the main actor.
private nonisolated final class NotificationReceiver: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        // While the app is open, it shows its own Stop button.
        completionHandler([])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let action = response.actionIdentifier
        Task { @MainActor in
            if action == BackupNotification.stopAction {
                NightController.shared.stopRinging()
            }
            completionHandler()
        }
    }
}
