import Foundation
import SleepCore

/// The words for a night and for each test.
extension NightPlan.Kind {
    var title: String {
        switch self {
        case .sleep: "Night"
        case .quick: "Quick test"
        case .backup: "Backup sound"
        case .locked: "30 minutes locked"
        case .night: "Full night"
        case .restart: "Restart (optional)"
        }
    }

    var duration: String {
        switch self {
        case .quick, .restart: "About 4 minutes"
        case .backup: "About 3 minutes"
        case .locked: "About 31 minutes"
        case .night, .sleep: "One night"
        }
    }

    var purpose: String {
        switch self {
        case .sleep:
            "Works out when you fall asleep and sets the alarm for the right time."
        case .quick:
            "Checks that SleepAlarm can replace an alarm while the phone is locked, and that the new one rings."
        case .backup:
            "SleepAlarm sets no alarm, on purpose. It has to notice that nothing is ringing and make the noise itself."
        case .locked:
            "The most important test. SleepAlarm has to keep recording, replace an alarm and ring on time while you leave the phone alone."
        case .night:
            "The same as the 30-minute test, but for a whole night."
        case .restart:
            "SleepAlarm closes itself after a minute, the way iOS sometimes closes apps at night. iOS should start it again within seconds."
        }
    }

    var steps: [String] {
        switch self {
        case .sleep:
            []
        case .quick:
            [
                "Put the band on and wait until this phone shows your heart rate.",
                "Tap Start, then lock the phone within a minute.",
                "Leave it locked. The alarm rings after 3 to 4 minutes.",
                "Stop the alarm and open SleepAlarm to see the result.",
            ]
        case .backup:
            [
                "Switch on silent mode and a Focus, such as Do Not Disturb.",
                "Tap \"Hear it for 3 seconds\" and turn the volume up until it would wake you.",
                "Tap Start and lock the phone. The beeping starts after 2 to 3 minutes.",
                "Open SleepAlarm and tap Stop.",
            ]
        case .locked:
            [
                "Switch on silent mode and a Focus, such as Do Not Disturb.",
                "Keep the band on. Leave the charger off, because that's the harder test.",
                "Tap Start, lock the phone and don't touch it.",
                "The alarm rings after about 30 minutes. Stop it and open SleepAlarm.",
            ]
        case .night:
            [
                "Set your normal alarm too. Don't rely on SleepAlarm yet.",
                "Connect the charger, and switch on silent mode and your Sleep Focus.",
                "Choose the latest time below. Set your normal alarm 5 minutes after it. Two alarms in the same minute can silence each other.",
                "Tap Start in bed and lock the phone.",
            ]
        case .restart:
            [
                "Tap Start and lock the phone within a minute.",
                "Leave it locked. The alarm rings after 3 to 4 minutes.",
                "Stop the alarm and open SleepAlarm. Don't open it before that.",
            ]
        }
    }

    /// What the alarm itself says.
    var alarmTitle: LocalizedStringResource {
        isWholeNight ? "Wake up" : "SleepAlarm test"
    }
}

extension NightReport.Verdict {
    var title: String {
        switch self {
        case .passed: "Passed"
        case .failed: "Failed"
        case .unclear: "Unclear"
        }
    }
}

/// A time with seconds, such as 04:30:05.
nonisolated func clock(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .standard)
}

/// A length of time in hours and minutes, such as 7 h 30 min.
nonisolated func duration(_ time: TimeInterval) -> String {
    let minutes = Int(time / 60)
    switch (minutes / 60, minutes % 60) {
    case (0, let minutes): return "\(minutes) min"
    case (let hours, 0): return "\(hours) h"
    case (let hours, let minutes): return "\(hours) h \(minutes) min"
    }
}

/// A heart rate without decimals.
nonisolated func bpm(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0)).rounded(rule: .down))
}

/// An error in plain words, followed by its technical name so it can be looked up.
nonisolated func describe(_ error: any Error) -> String {
    "\(error.localizedDescription) [\(error)]"
}
