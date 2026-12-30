import Foundation
import Testing
@testable import SleepCore

/// Plays a test or a night second by second, with a made-up clock and a made-up iOS.
struct Simulation {
    static let start = Date(timeIntervalSinceReferenceDate: 800_000_020)

    // What the test can change
    var phone = PhoneState.locked
    /// How late iOS rings an alarm. `nil` means never.
    var alarmDelay: TimeInterval? = 0
    /// How long the sleeper lets an alarm ring.
    var sleeperStopsAlarmAfter: TimeInterval = 5
    var iOSRefusesNewAlarms = false
    var iOSAnswersAboutAlarms = true
    var appIsRunning = true

    // What happened
    private(set) var record: NightRecord
    private(set) var now = Simulation.start
    private(set) var actions: [(time: Date, action: NightAction)] = []
    /// The alarms iOS has stored, and when they should ring.
    private(set) var alarms: [UUID: Date] = [:]
    private var ringingSince: [UUID: Date] = [:]

    init(_ plan: NightPlan) {
        record = NightRecord(plan: plan, fileName: "test.csv")
        if plan.setsAlarm {
            record.alarmWasSet(newAlarm(at: plan.latest))
        }
    }

    // MARK: Time

    mutating func run(for seconds: Int) {
        for _ in 0..<seconds {
            now += 1
            ringAlarms()
            if appIsRunning {
                step()
                checkThatAnAlarmIsSet()
            }
        }
    }

    mutating func run(until time: Date) {
        run(for: max(0, Int(time.timeIntervalSince(now).rounded(.up))))
    }

    // MARK: Things that can happen

    mutating func iOSLosesAlarms() {
        alarms = [:]
        ringingSince = [:]
    }

    mutating func startApp(byHand: Bool) {
        appIsRunning = true
        record.appRelaunched(at: Moment(time: now, phone: phone))
        if byHand {
            phone = .open
            record.lastRelaunchWasByHand()
        }
    }

    mutating func tapStopOnAlarm(iOSStillListsIt: Bool = false) {
        if !iOSStillListsIt { iOSLosesAlarms() }
        record.alarmWasStopped(at: now)
    }

    mutating func tapStopOnBackupSound() {
        record.backupStopped(at: now)
    }

    mutating func endByHand() {
        record.end(.cancelled, at: now)
    }

    func report(stats: RecordingStats? = nil) -> NightReport {
        let perfect = RecordingStats(
            start: Self.start,
            readings: (1...60).map { HeartRateReading(time: Self.start + Double($0), bpm: 55) }
        )
        return NightReport(record: record, stats: stats ?? perfect) { "\($0.timeIntervalSince(Self.start))" }
    }

    func verdict(_ title: String, stats: RecordingStats? = nil) -> NightReport.Verdict? {
        report(stats: stats).checks.first { $0.title == title }?.verdict
    }

    // MARK: The made-up iOS

    private mutating func newAlarm(at time: Date) -> NightRecord.Alarm {
        let alarm = NightRecord.Alarm(time: time)
        alarms[alarm.id] = time
        return alarm
    }

    private mutating func ringAlarms() {
        for (id, since) in ringingSince where now >= since + sleeperStopsAlarmAfter {
            ringingSince[id] = nil
            alarms[id] = nil
        }
        guard let alarmDelay else { return }
        for (id, time) in alarms where now >= time + alarmDelay && ringingSince[id] == nil {
            ringingSince[id] = now
        }
    }

    private var sighting: AlarmSighting {
        guard iOSAnswersAboutAlarms else { return .unknown }
        guard let id = record.alarm?.id, alarms[id] != nil else { return .gone }
        return ringingSince[id] == nil ? .scheduled : .ringing
    }

    // MARK: The app

    private mutating func step() {
        while appIsRunning, let action = record.nextAction(at: now, alarm: sighting, phone: phone) {
            actions.append((now, action))
            perform(action)
        }
    }

    private mutating func perform(_ action: NightAction) {
        let moment = Moment(time: now, phone: phone)
        switch action {
        case .replaceAlarm(let time):
            record.askedForNewAlarm(at: now)
            if iOSRefusesNewAlarms {
                record.replacingFailed("Refused", at: now)
            } else {
                let old = record.alarm
                record.alarmWasReplaced(by: newAlarm(at: time), at: moment)
                if let old { alarms[old.id] = nil }
            }
        case .restoreAlarm(let time):
            if iOSRefusesNewAlarms {
                record.restoringFailed("Refused", at: now)
            } else {
                record.alarmWasSet(newAlarm(at: time))
            }
        case .noteRinging: record.alarmStartedRinging(at: now)
        case .noteStopped: record.alarmWasStopped(at: now)
        case .startBackup(let reason): record.backupStarted(reason, at: moment)
        case .stopBackup: record.backupStopped(at: now)
        case .closeApp:
            record.appClosedItself(at: now)
            appIsRunning = false
        case .finish(let ending): record.end(ending, at: now)
        }
    }

    private func checkThatAnAlarmIsSet() {
        guard record.plan.setsAlarm, !iOSRefusesNewAlarms, record.ending == nil, now < record.due else { return }
        #expect(!alarms.isEmpty, "No alarm was set at \(now)")
    }
}
