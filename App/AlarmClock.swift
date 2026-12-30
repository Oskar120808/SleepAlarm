import ActivityKit
import AlarmKit
import AppIntents
import SleepCore
import SwiftUI

/// Sets, checks and cancels alarms through AlarmKit.
enum AlarmClock {
    enum Failure: LocalizedError {
        case notListed

        var errorDescription: String? { "iOS accepted the alarm but doesn't list it." }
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

        for _ in 0..<5 {
            if try AlarmManager.shared.alarms.contains(where: { $0.id == alarm.id }) { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        try? AlarmManager.shared.cancel(id: alarm.id)
        throw Failure.notListed
    }

    static func sighting(of id: UUID?) -> AlarmSighting {
        guard let alarms = try? AlarmManager.shared.alarms else { return .unknown }
        guard let alarm = alarms.first(where: { $0.id == id }) else { return .gone }
        return alarm.state == .alerting ? .ringing : .scheduled
    }

    static func cancel(_ id: UUID) throws {
        try AlarmManager.shared.cancel(id: id)
    }

    /// Also stops an alarm that's ringing.
    static func cancelAll(except id: UUID? = nil) {
        let alarms = (try? AlarmManager.shared.alarms) ?? []
        for alarm in alarms where alarm.id != id {
            if alarm.state == .alerting {
                try? AlarmManager.shared.stop(id: alarm.id)
            } else {
                try? AlarmManager.shared.cancel(id: alarm.id)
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
nonisolated struct StopAlarmIntent: LiveActivityIntent {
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

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) {
            try? AlarmManager.shared.stop(id: id)
        }
        await NightController.shared.alarmWasStopped(id: alarmID)
        return .result()
    }
}
