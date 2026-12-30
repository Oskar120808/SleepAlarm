import Foundation

/// Which alarms to set, and when. In a real night that depends on when you fall asleep. The tests follow a fixed plan.
public struct NightPlan: Codable, Equatable, Sendable {
    /// These names end up in saved nights and in file names, so don't rename them.
    public enum Kind: String, Codable, Sendable {
        /// A real night, with an alarm that depends on when you fall asleep.
        case sleep

        /// Replaces an alarm and rings, within a few minutes.
        case quick
        /// Sets no alarm at all, so the backup sound has to step in.
        case backup
        /// Half an hour with the phone locked.
        case locked
        /// A whole night, with an alarm that moves after an hour.
        case night
        /// Closes the app, so iOS has to start it again.
        case restart

        /// In the order in which to do them.
        public static let tests: [Kind] = [.quick, .backup, .locked, .night, .restart]

        public var isWholeNight: Bool { self == .sleep || self == .night }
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
    /// How long you want to sleep. Only a real night has this.
    public internal(set) var sleepLength: TimeInterval?
}

extension NightPlan {
    /// Sets the alarm for the latest time, and moves it once it's clear when you fell asleep.
    public static func sleep(start: Date, latest: Date, length: TimeInterval) -> NightPlan {
        NightPlan(
            kind: .sleep,
            start: start,
            latest: latest,
            setsAlarm: true,
            replacement: nil,
            closesAppAt: nil,
            sleepLength: length
        )
    }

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
    /// This tests the same thing that happens in a real night, but doesn't depend on when you fall asleep.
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
    public var roundedUpToMinute: Date {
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
