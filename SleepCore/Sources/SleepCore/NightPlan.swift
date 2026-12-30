import Foundation

/// Which alarms to set, and when. The tests below follow a fixed plan.
public struct NightPlan: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Replaces an alarm and rings, within a few minutes.
        case quick
        /// Sets no alarm at all, so the backup sound has to step in.
        case backup
        /// Half an hour with the phone locked.
        case locked
        /// A whole night.
        case night
        /// Closes the app, so iOS has to start it again.
        case restart
    }

    public struct Replacement: Codable, Equatable, Sendable {
        /// When the app replaces the first alarm.
        public let at: Date
        /// When the new alarm rings. Always earlier than the first one.
        public let newTime: Date
    }

    public let kind: Kind
    public let start: Date
    /// When the first alarm rings. Nothing may ring later than this.
    public let latest: Date
    /// False in the backup sound test, which leaves the alarm out on purpose.
    public let setsAlarm: Bool
    public let replacement: Replacement?
    /// When the app closes itself in the restart test.
    public let closesAppAt: Date?
}

extension NightPlan {
    public static func quick(start: Date) -> NightPlan {
        replacing(.quick, start: start, after: 60, ringingAfter: 3 * 60)
    }

    public static func locked(start: Date) -> NightPlan {
        replacing(.locked, start: start, after: 15 * 60, ringingAfter: 30 * 60)
    }

    public static func backup(start: Date) -> NightPlan {
        NightPlan(
            kind: .backup,
            start: start,
            latest: start.addingTimeInterval(2 * 60).roundedUpToMinute,
            setsAlarm: false,
            replacement: nil,
            closesAppAt: nil
        )
    }

    public static func restart(start: Date) -> NightPlan {
        NightPlan(
            kind: .restart,
            start: start,
            latest: start.addingTimeInterval(3 * 60).roundedUpToMinute,
            setsAlarm: true,
            replacement: nil,
            closesAppAt: start.addingTimeInterval(60)
        )
    }

    /// Sets the alarm for the latest time, then moves it 5 minutes earlier after an hour.
    /// That's about when the finished app would move it, once you're asleep.
    public static func night(start: Date, latest: Date) -> NightPlan {
        let hasTimeToReplace = latest.timeIntervalSince(start) >= shortestNight
        return NightPlan(
            kind: .night,
            start: start,
            latest: latest,
            setsAlarm: true,
            replacement: hasTimeToReplace
                ? Replacement(
                    at: start.addingTimeInterval(min(60 * 60, latest.timeIntervalSince(start) / 2)),
                    newTime: latest.addingTimeInterval(-5 * 60)
                )
                : nil,
            closesAppAt: nil
        )
    }

    /// In a shorter night there's no sensible moment to replace the alarm.
    public static let shortestNight: TimeInterval = 30 * 60

    private static func replacing(
        _ kind: Kind,
        start: Date,
        after replaceAfter: TimeInterval,
        ringingAfter: TimeInterval
    ) -> NightPlan {
        let newTime = start.addingTimeInterval(ringingAfter).roundedUpToMinute
        return NightPlan(
            kind: kind,
            start: start,
            latest: newTime.addingTimeInterval(60),
            setsAlarm: true,
            replacement: Replacement(at: start.addingTimeInterval(replaceAfter), newTime: newTime),
            closesAppAt: nil
        )
    }
}

extension Date {
    /// Alarms are set on whole minutes, so nobody has to wonder whether iOS ignores the seconds.
    var roundedUpToMinute: Date {
        Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
    }
}

extension Calendar {
    /// The next moment the clock shows this time. When the clocks go forward and skip it, this is
    /// the first moment after the jump. When they go back and show it twice, it's the first one.
    public func next(hour: Int, minute: Int, after date: Date) -> Date {
        nextDate(
            after: date,
            matching: DateComponents(hour: hour, minute: minute),
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        ) ?? date.addingTimeInterval(24 * 60 * 60)
    }
}
