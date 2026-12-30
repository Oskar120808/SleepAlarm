import ActivityKit
import AlarmKit
import AppIntents
import SleepCore
import SwiftUI

/// Sets, checks and cancels alarms through AlarmKit.
///
/// AlarmKit can take long to answer. If that happens while the alarm is due, the app still has to make
/// its own noise, so nothing here keeps the main thread waiting.
enum AlarmClock {
    enum Failure: LocalizedError {
        case notListed

        var errorDescription: String? { "iOS accepted the alarm but doesn't list it." }
    }

    /// Does one thing at a time and in order, so `cancelAll` can't catch an alarm that's set after it.
    private nonisolated static let queue = DispatchQueue(label: "local.sleepalarm.alarms")

    private static func onQueue<Answer: Sendable>(
        _ work: @escaping @Sendable () throws -> Answer
    ) async throws -> Answer {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try work() })
            }
        }
    }

    static func authorizationState() async -> AlarmManager.AuthorizationState {
        (try? await onQueue { AlarmManager.shared.authorizationState }) ?? .notDetermined
    }

    /// Sets an alarm and makes sure that iOS really has it.
    static func set(_ alarm: NightRecord.Alarm, title: LocalizedStringResource) async throws {
        let attributes = AlarmAttributes<WakeUpMetadata>(
            presentation: AlarmPresentation(alert: alert(title)),
            tintColor: .orange
        )
        _ = try await AlarmManager.shared.schedule(
            id: alarm.id,
            configuration: .alarm(
                schedule: .fixed(alarm.time),
                attributes: attributes,
                stopIntent: StopAlarmIntent(alarmID: alarm.id.uuidString)
            )
        )

        do {
            for _ in 0..<5 {
                if try await alarms().contains(where: { $0.id == alarm.id }) { return }
                try await Task.sleep(for: .milliseconds(200))
            }
            throw Failure.notListed
        } catch {
            // The app will try again with another alarm, and two in the same minute can silence each other.
            try? await cancel(alarm.id)
            throw error
        }
    }

    /// Every alarm of this app that iOS knows about.
    static func alarms() async throws -> [Alarm] {
        try await onQueue { try AlarmManager.shared.alarms }
    }

    static func cancel(_ id: UUID) async throws {
        try await onQueue { try AlarmManager.shared.cancel(id: id) }
    }

    static func stop(_ id: UUID) async throws {
        try await onQueue { try AlarmManager.shared.stop(id: id) }
    }

    /// Also stops an alarm that's ringing.
    static func cancelAll() async {
        try? await onQueue {
            for alarm in try AlarmManager.shared.alarms {
                if alarm.state == .alerting {
                    try? AlarmManager.shared.stop(id: alarm.id)
                } else {
                    try? AlarmManager.shared.cancel(id: alarm.id)
                }
            }
        }
    }

    private static func alert(_ title: LocalizedStringResource) -> AlarmPresentation.Alert {
        if #available(iOS 26.1, *) {
            return AlarmPresentation.Alert(title: title)
        }
        return AlarmPresentation.Alert(
            title: title,
            stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle")
        )
    }
}

/// AlarmKit wants a type for extra data. There isn't any.
nonisolated struct WakeUpMetadata: AlarmMetadata {}

/// Runs when somebody taps Stop on the alarm. This way the app also hears about it when it isn't running.
struct StopAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop the alarm"
    static let isDiscoverable = false

    @Parameter(title: "Alarm")
    var alarmID: String

    init() {
        alarmID = ""
    }

    init(alarmID: String) {
        self.alarmID = alarmID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        NightController.shared.alarmWasStopped(id: alarmID)
        if let id = UUID(uuidString: alarmID) {
            try? await AlarmClock.stop(id)
        }
        return .result()
    }
}
