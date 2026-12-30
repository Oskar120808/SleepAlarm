import Foundation

/// Decides when to ask iOS about the alarm, and what to believe while it hasn't answered.
///
/// If iOS doesn't answer, its alarm service may be stuck, and then the alarm may not ring either.
/// So the app never waits long, and carries on without an answer.
public struct AlarmWatch: Equatable, Sendable {
    /// The alarm that the last answer was about.
    private var alarm: UUID?
    private var sighting = AlarmSighting.unknown
    private var nextQuestion = Date.distantPast
    /// Since when iOS has owed an answer.
    private var waitingSince: Date?

    public init() {}

    /// Right away for a new alarm, then once a minute, and about every second once the alarm is due.
    public func shouldAsk(about alarm: UUID, at now: Date) -> Bool {
        waitingSince == nil && (alarm != self.alarm || now >= nextQuestion)
    }

    public mutating func asked(at now: Date) {
        waitingSince = now
    }

    public mutating func answered(_ sighting: AlarmSighting, about alarm: NightRecord.Alarm, at now: Date) {
        waitingSince = nil
        self.alarm = alarm.id
        self.sighting = sighting
        let watchedCloselyFrom = alarm.time.addingTimeInterval(-Tuning.alarmWatchedClosely)
        nextQuestion = now < watchedCloselyFrom
            ? min(now.addingTimeInterval(Tuning.alarmCheckInterval), watchedCloselyFrom)
            : now.addingTimeInterval(0.5)
    }

    /// What iOS says about this alarm. `nil` means that its answer should be here any moment.
    public func sighting(of alarm: UUID, at now: Date) -> AlarmSighting? {
        if let waitingSince {
            return now.timeIntervalSince(waitingSince) < Tuning.alarmAnswerLimit ? nil : .unknown
        }
        return alarm == self.alarm ? sighting : nil
    }
}
