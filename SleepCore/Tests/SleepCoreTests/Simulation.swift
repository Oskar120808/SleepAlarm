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
    /// How long iOS takes to say what an alarm is doing. `nil` means that it never does.
    var iOSAnswersAfter: TimeInterval? = 0
    var iOSAnswersWithAnError = false
    var appIsRunning = true
    /// The heart rate this many seconds after the start. 0 means that the band isn't on a wrist,
    /// and `nil` that nothing arrives.
    var heartRate: (Int) -> Int? = { _ in nil }

    // What happened
    private(set) var record: NightRecord
    private(set) var now: Date
    private(set) var actions: [(time: Date, action: NightAction)] = []
    /// The alarms iOS has stored, and when they should ring.
    private(set) var alarms: [UUID: Date] = [:]
    /// How often the app asked iOS about an alarm.
    private(set) var questions = 0
    private var ringingSince: [UUID: Date] = [:]
    private var alarmsLostAt: Date?

    private var watch = AlarmWatch()
    private var openQuestion: (alarm: NightRecord.Alarm, askedAt: Date)?
    private var detector: SleepDetector?
    private var recording: [HeartRateReading] = []
    private let usualBaseline: Double?

    init(_ plan: NightPlan, usualBaseline: Double? = nil) {
        now = plan.start
        self.usualBaseline = usualBaseline
        record = NightRecord(plan: plan, fileName: "test.csv")
        startDetector()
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
                if let bpm = heartRate(Int(now.timeIntervalSince(record.plan.start).rounded())) {
                    let reading = HeartRateReading(time: now, bpm: bpm)
                    recording.append(reading)
                    detector?.add(reading)
                }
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
        alarmsLostAt = now
    }

    mutating func startApp(byHand: Bool) {
        appIsRunning = true
        watch = AlarmWatch()
        openQuestion = nil
        startDetector()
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

    private func answer(about alarm: UUID) -> AlarmSighting {
        if iOSAnswersWithAnError { return .unknown }
        guard alarms[alarm] != nil else { return .gone }
        return ringingSince[alarm] == nil ? .scheduled : .ringing
    }

    // MARK: The app

    private mutating func startDetector() {
        guard record.plan.sleepLength != nil else { return }
        detector = SleepDetector(start: record.plan.start, usualBaseline: usualBaseline, readings: recording)
    }

    private mutating func step() {
        detector?.update(at: now)
        if let findings = detector?.findings, findings != record.sleep, record.rangAt == nil {
            record.sleepFindingsChanged(to: findings)
        }
        while
            appIsRunning,
            let sighting = lookAtAlarm(),
            let action = record.nextAction(at: now, alarm: sighting, phone: phone)
        {
            actions.append((now, action))
            perform(action)
        }
    }

    private mutating func lookAtAlarm() -> AlarmSighting? {
        guard let alarm = record.alarm else { return .gone }
        if watch.shouldAsk(about: alarm.id, at: now) {
            watch.asked(at: now)
            openQuestion = (alarm, now)
            questions += 1
        }
        if let question = openQuestion, let iOSAnswersAfter, now >= question.askedAt + iOSAnswersAfter {
            openQuestion = nil
            watch.answered(answer(about: question.alarm.id), about: question.alarm, at: now)
        }
        return watch.sighting(of: alarm.id, at: now)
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
        if record.due > record.plan.latest {
            Issue.record("The alarm is later than the latest time at \(now)")
        }
        guard record.plan.setsAlarm, !iOSRefusesNewAlarms, record.ending == nil, now < record.due else { return }
        // The app checks once a minute, so that's how long it may take to notice.
        if let alarmsLostAt, now < alarmsLostAt + Tuning.alarmCheckInterval { return }
        #expect(!alarms.isEmpty, "No alarm was set at \(now)")
    }
}
