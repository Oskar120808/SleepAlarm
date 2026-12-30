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
    /// When the app first asked iOS for the new alarm.
    public private(set) var replaceAskedAt: Date?
    public private(set) var replaced: Moment?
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

        if sighting == .ringing {
            if rangAt == nil { return .noteRinging }
            // The real alarm has taken over from the backup sound.
            return isBackupSounding ? .stopBackup : nil
        }

        if rangAt != nil {
            // It rang earlier. If it doesn't any more, somebody stopped it.
            return sighting == .unknown ? nil : .noteStopped
        }

        if let backup {
            if backup.stoppedAt != nil { return .finish(.backup) }
            let lastedTooLong = now >= backup.started.time.addingTimeInterval(Tuning.backupMaximum)
            return lastedTooLong ? .stopBackup : nil
        }

        if now >= due {
            return actionForSilentAlarm(at: now, sighting: sighting, phone: phone)
        }
        return actionBeforeAlarm(at: now, sighting: sighting, phone: phone)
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
        if let replacement = plan.replacement, shouldReplace(replacement, at: now) {
            return .replaceAlarm(with: replacement.newTime)
        }
        return nil
    }

    private func shouldReplace(_ replacement: NightPlan.Replacement, at now: Date) -> Bool {
        guard
            replaced == nil,
            now >= replacement.at,
            // With less than half a minute to go, the alarm that's already set is the safer one.
            now < replacement.newTime.addingTimeInterval(-30),
            replaceFailures.count < Tuning.replaceAttempts
        else { return false }

        guard let lastFailure = replaceFailures.last else { return true }
        return now >= lastFailure.time.addingTimeInterval(Tuning.retryDelay)
    }
}

// MARK: - Writing down what happened

extension NightRecord {
    /// The first alarm of the night, or one that had to be set again.
    public mutating func alarmWasSet(_ alarm: Alarm) {
        self.alarm = alarm
        restoreFailure = nil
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
