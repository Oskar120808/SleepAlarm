import Foundation

/// What a finished test or night showed, in plain words.
public struct NightReport: Equatable, Sendable {
    public enum Verdict: String, Equatable, Sendable {
        case passed
        case failed
        /// The test couldn't show it either way.
        case unclear
    }

    public struct Check: Equatable, Sendable {
        public let title: String
        public let verdict: Verdict
        public let detail: String

        init(_ title: String, _ verdict: Verdict, _ detail: String) {
            self.title = title
            self.verdict = verdict
            self.detail = detail
        }
    }

    public let checks: [Check]

    public var verdict: Verdict {
        if checks.contains(where: { $0.verdict == .failed }) { return .failed }
        if checks.contains(where: { $0.verdict == .unclear }) { return .unclear }
        return .passed
    }

    /// - Parameter clock: Turns a moment into a time on the clock, such as 04:30:05.
    public init(record: NightRecord, stats: RecordingStats, clock: (Date) -> String) {
        checks = [
            Self.recordingCheck(record, stats, clock),
            Self.replacingCheck(record, clock),
            Self.movingCheck(record, clock),
            Self.alarmCheck(record, clock),
            Self.backupCheck(record, clock),
            Self.restartCheck(record, clock),
        ].compactMap { $0 }
    }
}

// MARK: - The checks

extension NightReport {
    private static func recordingCheck(
        _ record: NightRecord,
        _ stats: RecordingStats,
        _ clock: (Date) -> String
    ) -> Check? {
        // The backup sound has to work without the band too.
        guard record.plan.kind != .backup else { return nil }

        let title = "Heart rate recorded"
        guard stats.readings > 0 else {
            return Check(title, .failed, "No heart rate arrived.")
        }
        let gap = stats.longestGap
        let limit = record.plan.kind.isWholeNight ? Tuning.longestGoodGapAtNight : Tuning.longestGoodGap
        guard gap.duration <= limit else {
            return Check(
                title, .failed,
                "\(stats.readings) readings, but none from \(clock(gap.start)) to \(clock(gap.end))."
            )
        }
        return Check(title, .passed, "\(stats.readings) readings. The longest gap was \(text(gap.duration)).")
    }

    private static func replacingCheck(_ record: NightRecord, _ clock: (Date) -> String) -> Check? {
        guard let replacement = record.plan.replacement else { return nil }

        let title = "Alarm replaced in the background"
        if let replaced = record.replaced {
            let time = clock(replaced.time)
            switch replaced.phone {
            case .locked:
                return Check(title, .passed, "Replaced at \(time) with the phone locked.")
            case .background:
                return Check(title, .passed, "Replaced at \(time) with SleepAlarm in the background.")
            case .open:
                return Check(
                    title, .unclear,
                    "Replaced at \(time), but SleepAlarm was open at that moment. Lock the phone right after you start."
                )
            }
        }
        if let failure = record.replaceFailures.last {
            return Check(title, .failed, "\(record.replaceFailures.count) attempts failed. Last error: \(failure.text)")
        }
        if let askedAt = record.replaceAskedAt {
            return Check(title, .failed, "SleepAlarm asked for a new alarm at \(clock(askedAt)), but iOS never answered.")
        }
        if let endedAt = record.endedAt, endedAt < replacement.at {
            return Check(title, .unclear, "The test ended before it was time.")
        }
        return Check(title, .failed, "SleepAlarm wasn't running at \(clock(replacement.at)).")
    }

    /// In a real night, the alarm belongs a fixed time after you fell asleep.
    private static func movingCheck(_ record: NightRecord, _ clock: (Date) -> String) -> Check? {
        guard record.plan.sleepLength != nil, let alarm = record.alarm else { return nil }

        let title = "Alarm moved"
        let right = record.rightTime(at: record.plan.latest)
        guard alarm.time != right else {
            guard let replaced = record.replaced, right != record.plan.latest else { return nil }
            return Check(title, .passed, "Moved to \(clock(right)) at \(clock(replaced.time)).")
        }
        let error = record.replaceFailures.last.map { " Last error: \($0.text)" } ?? ""
        return Check(title, .failed, "It belonged at \(clock(right)), but it was set for \(clock(alarm.time)).\(error)")
    }

    private static func alarmCheck(_ record: NightRecord, _ clock: (Date) -> String) -> Check? {
        guard record.plan.setsAlarm else { return nil }

        let title = "Alarm rang on time"
        let due = "It was due at \(clock(record.due))"
        if let rangAt = record.rangAt {
            guard record.sawItRing else {
                return Check(title, .unclear, "\(due) and stopped at \(clock(rangAt)). SleepAlarm didn't see it start.")
            }
            let isOnTime = rangAt.timeIntervalSince(record.due) <= Tuning.longestGoodDelay
            return Check(title, isOnTime ? .passed : .failed, "\(due) and rang at \(clock(rangAt)).")
        }
        if record.backup != nil {
            return Check(title, .failed, "\(due) and wasn't ringing \(text(Tuning.backupDelay)) later.")
        }
        if record.ending == .missed {
            return Check(title, .unclear, "\(due), but SleepAlarm wasn't running then, so it can't tell.")
        }
        // Somebody who's up before the alarm ends the night by hand. Nothing is wrong with that.
        guard record.plan.kind != .sleep else { return nil }
        return Check(title, .unclear, "\(due), but the test ended before that.")
    }

    private static func backupCheck(_ record: NightRecord, _ clock: (Date) -> String) -> Check? {
        if let backup = record.backup, backup.reason == .ignored {
            return Check(
                "Backup sound joined in", .passed,
                "At \(clock(backup.started.time)), because the alarm had been ringing for \(text(Tuning.joinInAfter)) without being stopped. "
                    + "If you didn't hear the alarm before that, it was silent or too quiet."
            )
        }

        let title = "Backup sound started"
        guard let backup = record.backup else {
            // It's only missing if there was no alarm.
            guard !record.plan.setsAlarm else { return nil }
            return record.ending == .missed
                ? Check(title, .failed, "SleepAlarm wasn't running at \(clock(record.due)).")
                : Check(title, .unclear, "The test ended before it was time.")
        }
        let delay = backup.started.time.timeIntervalSince(record.due)
        let isOnTime = delay <= Tuning.backupDelay + Tuning.longestGoodBackupDelay
        return Check(
            title, isOnTime ? .passed : .failed,
            "Started at \(clock(backup.started.time)), \(text(delay)) after the alarm was due."
        )
    }

    private static func restartCheck(_ record: NightRecord, _ clock: (Date) -> String) -> Check? {
        guard record.plan.closesAppAt != nil else {
            guard let relaunch = record.relaunches.last else { return nil }
            let who = relaunch.phone == .open ? "you opened it" : "iOS started it"
            return Check("App kept running", .unclear, "SleepAlarm was closed. At \(clock(relaunch.time)) \(who) again.")
        }

        let title = "iOS started the app again"
        guard let closedAt = record.closedItselfAt else {
            return Check(title, .unclear, "SleepAlarm never closed itself, because it stayed open on the screen.")
        }
        guard let relaunch = record.relaunches.first(where: { $0.time >= closedAt }) else {
            return Check(title, .failed, "SleepAlarm closed itself at \(clock(closedAt)) and wasn't started again.")
        }
        guard relaunch.phone != .open else {
            return Check(
                title, .failed,
                "SleepAlarm closed itself at \(clock(closedAt)). It only came back when you opened it at \(clock(relaunch.time))."
            )
        }
        return Check(title, .passed, "It took \(text(relaunch.time.timeIntervalSince(closedAt))).")
    }

    private static func text(_ duration: TimeInterval) -> String {
        let seconds = Int(duration.rounded())
        if seconds == 1 { return "1 second" }
        if seconds < 120 { return "\(seconds) seconds" }
        return "\(seconds / 60) minutes"
    }
}
