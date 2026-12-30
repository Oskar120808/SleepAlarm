import Foundation

/// What iOS says about the alarm that counts right now.
public enum AlarmSighting: Equatable, Sendable {
    case scheduled
    case ringing
    /// iOS doesn't list it (any more).
    case gone
    /// iOS answered with an error, or not at all.
    case unknown
}

/// The next thing the app has to do.
public enum NightAction: Equatable, Sendable {
    /// Set a new alarm, check that iOS lists it, then cancel the old one.
    case replaceAlarm(with: Date)
    /// The alarm has disappeared before it was due, so set it again.
    case restoreAlarm(for: Date)
    /// Write down that the alarm has started ringing.
    case noteRinging
    /// Write down that somebody stopped the alarm.
    case noteStopped
    case startBackup(NightRecord.BackupReason)
    case stopBackup
    case closeApp
    case finish(NightRecord.Ending)
}

/// Everything the app has to remember during a night. It's saved to disk after every change, so the
/// app can carry on when iOS closes and restarts it.
///
/// It also decides what happens next, without touching iOS itself. That way whole nights can be
/// tested in a moment, with a made-up clock and made-up alarms.
public struct NightRecord: Codable, Equatable, Sendable {
    public struct Alarm: Codable, Equatable, Sendable {
        public let id: UUID
        public let time: Date

        public init(id: UUID = UUID(), time: Date) {
            self.id = id
            self.time = time
        }
    }

    public enum BackupReason: String, Codable, Sendable {
        /// iOS still lists the alarm, but it isn't ringing.
        case late
        /// The alarm has disappeared without ringing.
        case gone
        /// iOS didn't say what happened to it.
        case unknown
        /// The backup sound test never set one.
        case notSet = "not_set"
        /// The alarm has been ringing for a while, but nobody has stopped it.
        case ignored
    }

    public struct Backup: Codable, Equatable, Sendable {
        public let reason: BackupReason
        public let started: Moment
        public internal(set) var stoppedAt: Date?
    }

    public struct Failure: Codable, Equatable, Sendable {
        public let time: Date
        public let text: String
    }

    public enum Ending: String, Codable, Sendable {
        /// The alarm rang and was stopped.
        case rang
        /// The backup sound was stopped.
        case backup
        /// The app wasn't running when the alarm was due, so it can't tell whether it rang.
        case missed
        /// Ended by hand.
        case cancelled
    }

    public let plan: NightPlan
    public let fileName: String
    /// The alarm that counts. Any other alarm of this app is a leftover.
    public private(set) var alarm: Alarm?
    /// What the heart rate has said about falling asleep. Only a real night looks for that.
    public private(set) var sleep: SleepFindings?
    /// When the app first asked iOS for a new alarm.
    public private(set) var replaceAskedAt: Date?
    /// When the alarm was last moved to another time.
    public private(set) var replaced: Moment?
    /// Failed attempts to move the alarm to where it belongs now.
    public private(set) var replaceFailures: [Failure] = []
    public private(set) var restoreFailure: Failure?
    /// When the alarm started ringing. If the app didn't see that, it's when the alarm was stopped.
    public private(set) var rangAt: Date?
    public private(set) var sawItRing = false
    public private(set) var stoppedAt: Date?
    public private(set) var backup: Backup?
    public private(set) var closedItselfAt: Date?
    /// When the app was started again during the night.
    public private(set) var relaunches: [Moment] = []
    public private(set) var ending: Ending?
    public private(set) var endedAt: Date?

    public init(plan: NightPlan, fileName: String) {
        self.plan = plan
        self.fileName = fileName
    }

    /// When something has to ring.
    public var due: Date { alarm?.time ?? plan.latest }

    /// How long it lasted. `nil` while it's still running.
    public var length: TimeInterval? { endedAt?.timeIntervalSince(plan.start) }

    public var isRinging: Bool { rangAt != nil && stoppedAt == nil }

    public var isBackupSounding: Bool {
        guard let backup else { return false }
        return backup.stoppedAt == nil
    }
}

// MARK: - Deciding what's next

extension NightRecord {
    public func nextAction(at now: Date, alarm sighting: AlarmSighting, phone: PhoneState) -> NightAction? {
        guard ending == nil else { return nil }

        // This comes first, because iOS sometimes lists an alarm as ringing after it was stopped.
        if stoppedAt != nil { return .finish(.rang) }

        if let backup, backup.stoppedAt == nil, now >= backup.started.time.addingTimeInterval(Tuning.backupMaximum) {
            return .stopBackup
        }
        if sighting == .ringing || (rangAt != nil && sighting == .unknown) {
            return actionWhileRinging(at: now)
        }
        // It rang earlier and doesn't any more, so somebody stopped it.
        if rangAt != nil { return .noteStopped }

        if let backup {
            return backup.stoppedAt == nil ? nil : .finish(.backup)
        }
        if now >= due {
            return actionForSilentAlarm(at: now, sighting: sighting, phone: phone)
        }
        return actionBeforeAlarm(at: now, sighting: sighting, phone: phone)
    }

    private func actionWhileRinging(at now: Date) -> NightAction? {
        guard let rangAt else { return .noteRinging }

        // Two alarms in the same minute can silence each other, and then iOS still says that this one is ringing.
        // It may also just be too quiet.
        let isIgnored = now >= rangAt.addingTimeInterval(Tuning.joinInAfter)
        if isBackupSounding {
            // Before that, the real alarm takes over from the backup sound.
            return isIgnored ? nil : .stopBackup
        }
        return isIgnored && backup?.reason != .ignored ? .startBackup(.ignored) : nil
    }

    private func actionForSilentAlarm(at now: Date, sighting: AlarmSighting, phone: PhoneState) -> NightAction? {
        let backupTime = due.addingTimeInterval(Tuning.backupDelay)
        guard now >= backupTime else { return nil }

        if now >= due.addingTimeInterval(Tuning.backupWindow) {
            return .finish(.missed)
        }
        // Somebody who has just opened the app doesn't need to be woken up.
        if phone == .open, let relaunch = relaunches.last, relaunch.time >= backupTime {
            return .finish(.missed)
        }

        guard plan.setsAlarm else { return .startBackup(.notSet) }
        switch sighting {
        case .scheduled, .ringing: return .startBackup(.late)
        case .gone: return .startBackup(.gone)
        case .unknown: return .startBackup(.unknown)
        }
    }

    private func actionBeforeAlarm(at now: Date, sighting: AlarmSighting, phone: PhoneState) -> NightAction? {
        if plan.setsAlarm, sighting == .gone {
            let mayTry = restoreFailure.map { now >= $0.time.addingTimeInterval(Tuning.retryDelay) } ?? true
            return mayTry ? .restoreAlarm(for: due) : nil
        }
        if let closesAppAt = plan.closesAppAt, closedItselfAt == nil, now >= closesAppAt, phone != .open {
            return .closeApp
        }
        if let time = betterTime(at: now), mayTryToReplace(at: now) {
            return .replaceAlarm(with: time)
        }
        return nil
    }

    /// When the alarm should ring, going by what's known at this moment.
    public func rightTime(at now: Date) -> Date {
        if let replacement = plan.replacement, now >= replacement.at {
            return replacement.newTime
        }
        guard let length = plan.sleepLength, let start = sleep?.start else { return plan.latest }
        return min(start.addingTimeInterval(length).roundedUpToMinute, plan.latest)
    }

    /// Where to move the alarm. `nil` if it's already right, or if it's due so soon that it's safer not to touch it.
    private func betterTime(at now: Date) -> Date? {
        guard let alarm else { return nil }
        let right = rightTime(at: now)
        let soonest = now.addingTimeInterval(Tuning.shortestNotice).roundedUpToMinute
        if right < soonest {
            // The app found out too late, for example because it was closed. So it rings as soon as it safely can.
            return alarm.time > soonest ? soonest : nil
        }
        return alarm.time == right || alarm.time < soonest ? nil : right
    }

    private func mayTryToReplace(at now: Date) -> Bool {
        guard let lastFailure = replaceFailures.last else { return true }
        let delay = replaceFailures.count < Tuning.replaceAttempts ? Tuning.retryDelay : Tuning.longRetryDelay
        return now >= lastFailure.time.addingTimeInterval(delay)
    }
}

// MARK: - Writing down what happened

extension NightRecord {
    /// The first alarm of the night, or one that had to be set again.
    public mutating func alarmWasSet(_ alarm: Alarm) {
        self.alarm = alarm
        restoreFailure = nil
    }

    public mutating func sleepFindingsChanged(to findings: SleepFindings) {
        sleep = findings
        // The alarm may belong somewhere else now, and that hasn't been tried yet.
        replaceFailures = []
    }

    public mutating func askedForNewAlarm(at time: Date) {
        replaceAskedAt = replaceAskedAt ?? time
    }

    public mutating func alarmWasReplaced(by alarm: Alarm, at moment: Moment) {
        self.alarm = alarm
        replaced = moment
    }

    public mutating func replacingFailed(_ text: String, at time: Date) {
        replaceFailures.append(Failure(time: time, text: text))
    }

    public mutating func restoringFailed(_ text: String, at time: Date) {
        restoreFailure = Failure(time: time, text: text)
    }

    public mutating func alarmStartedRinging(at time: Date) {
        rangAt = rangAt ?? time
        sawItRing = true
    }

    public mutating func alarmWasStopped(at time: Date) {
        // Only an alarm that rings can be stopped, even if the app never saw it ring.
        rangAt = rangAt ?? time
        stoppedAt = stoppedAt ?? time
    }

    public mutating func backupStarted(_ reason: BackupReason, at moment: Moment) {
        backup = Backup(reason: reason, started: moment)
    }

    public mutating func backupStopped(at time: Date) {
        backup?.stoppedAt = time
    }

    public mutating func appClosedItself(at time: Date) {
        closedItselfAt = time
    }

    public mutating func appRelaunched(at moment: Moment) {
        relaunches.append(moment)
    }

    /// iOS starts the app in the background first, even when you open it. This corrects the last start.
    public mutating func lastRelaunchWasByHand() {
        guard let last = relaunches.popLast() else { return }
        relaunches.append(Moment(time: last.time, phone: .open))
    }

    public mutating func end(_ ending: Ending, at time: Date) {
        self.ending = ending
        endedAt = time
    }
}
