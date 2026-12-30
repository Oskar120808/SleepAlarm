import Foundation
import Testing
@testable import SleepCore

@Suite("A test or a night, from start to finish")
struct NightRecordTests {
    let start = Simulation.start

    @Test("Everything works")
    func everythingWorks() throws {
        let plan = NightPlan.quick(start: start)
        let replacement = try #require(plan.replacement)
        var night = Simulation(plan)
        night.run(for: 10 * 60)

        #expect(night.actions.map { $0.action } == [
            .replaceAlarm(with: replacement.newTime),
            .noteRinging,
            .noteStopped,
            .finish(.rang),
        ])
        #expect(night.record.replaced == Moment(time: replacement.at, phone: .locked))
        #expect(night.record.rangAt == replacement.newTime)
        #expect(night.record.ending == .rang)
        #expect(night.alarms.isEmpty)
        #expect(night.report().verdict == .passed)
    }

    @Test("Nobody stops the alarm: after 2 minutes the backup sound joins in, for 15 minutes")
    func ringsUntilStopped() throws {
        var night = Simulation(.quick(start: start))
        night.sleeperStopsAlarmAfter = 20 * 60
        let rings = try #require(night.record.plan.replacement).newTime
        night.run(until: rings + 119)
        #expect(night.record.isRinging)
        #expect(night.record.backup == nil)

        night.run(for: 1)
        #expect(night.record.isRinging)
        #expect(night.record.isBackupSounding)
        #expect(night.record.backup?.reason == .ignored)

        night.run(until: rings + 19 * 60)
        #expect(night.record.isRinging)
        #expect(night.record.backup?.stoppedAt == rings + 17 * 60)
        #expect(night.record.ending == nil)

        night.run(until: rings + 21 * 60)
        #expect(night.record.ending == .rang)
        #expect(night.verdict("Alarm rang on time") == .passed)
        #expect(night.verdict("Backup sound joined in") == .passed)
    }

    @Test("Stopping the alarm also ends the backup sound that joined in")
    func stoppedAfterTheBackupJoinedIn() {
        var night = Simulation(.quick(start: start))
        night.sleeperStopsAlarmAfter = 3 * 60
        night.run(for: 10 * 60)
        #expect(night.record.backup?.reason == .ignored)
        #expect(night.record.ending == .rang)
        #expect(night.report().verdict == .passed)
    }

    @Test("iOS stops answering while the alarm rings: the backup sound joins in all the same")
    func iOSStopsAnsweringWhileRinging() {
        var night = Simulation(.quick(start: start))
        night.sleeperStopsAlarmAfter = 3600
        night.run(until: night.record.plan.latest)
        #expect(night.record.isRinging)
        night.iOSAnswersAfter = nil
        night.run(for: 3 * 60)
        #expect(night.record.backup?.reason == .ignored)
        #expect(night.record.isBackupSounding)
    }

    @Test("A late alarm that nobody stops: the backup sound comes back after 2 minutes")
    func lateAndIgnored() {
        var night = Simulation(.quick(start: start))
        night.alarmDelay = 43
        night.sleeperStopsAlarmAfter = 3600
        night.run(until: night.record.plan.latest)
        #expect(night.record.rangAt != nil)
        #expect(!night.record.isBackupSounding)
        night.run(for: 2 * 60)
        #expect(night.record.isBackupSounding)
        #expect(night.record.backup?.reason == .ignored)
        #expect(night.verdict("Alarm rang on time") == .failed)
    }

    @Test("A stopped alarm ends the night, even if iOS still lists it as ringing")
    func stoppedButStillListed() {
        var night = Simulation(.quick(start: start))
        night.sleeperStopsAlarmAfter = 3600
        night.run(until: night.record.plan.latest)
        #expect(night.record.isRinging)

        night.tapStopOnAlarm(iOSStillListsIt: true)
        night.run(for: 1)
        #expect(night.record.ending == .rang)
        #expect(night.report().verdict == .passed)
    }

    @Test("The old alarm is gone after the new one is set")
    func onlyOneAlarmIsLeft() throws {
        let plan = NightPlan.locked(start: start)
        let replacement = try #require(plan.replacement)
        var night = Simulation(plan)
        night.run(until: replacement.at + 1)
        #expect(Array(night.alarms.values) == [replacement.newTime])
    }

    @Test("iOS refuses to replace the alarm: the first alarm stays, and the app keeps trying now and then")
    func replacingFails() throws {
        let plan = NightPlan.locked(start: start)
        let replacement = try #require(plan.replacement)
        var night = Simulation(plan)
        night.iOSRefusesNewAlarms = true
        night.run(for: 40 * 60)

        #expect(night.record.replaceFailures.map { $0.time.timeIntervalSince(replacement.at) } == [0, 10, 20, 320, 620])
        #expect(night.record.replaced == nil)
        #expect(night.record.rangAt == plan.latest)
        #expect(night.verdict("Alarm replaced in the background") == .failed)
        #expect(night.verdict("Alarm rang on time") == .passed)
    }

    @Test("The alarm rings late: the backup sound steps in until it does")
    func alarmIsLate() {
        var night = Simulation(.quick(start: start))
        night.alarmDelay = 43
        night.run(for: 10 * 60)

        let due = night.record.due
        #expect(night.record.backup?.reason == .late)
        #expect(night.record.backup?.started.time == due + 10)
        #expect(night.record.backup?.stoppedAt == due + 43)
        #expect(night.record.rangAt == due + 43)
        #expect(night.record.ending == .rang)
        #expect(night.verdict("Alarm rang on time") == .failed)
        #expect(night.verdict("Backup sound started") == .passed)
    }

    @Test("The alarm never rings: the backup sound plays until it's stopped")
    func alarmNeverRings() {
        var night = Simulation(.quick(start: start))
        night.alarmDelay = nil
        night.run(until: night.record.plan.latest + 60)
        #expect(night.record.isBackupSounding)

        night.tapStopOnBackupSound()
        night.run(for: 5)
        #expect(!night.record.isBackupSounding)
        #expect(night.record.ending == .backup)
        #expect(night.verdict("Alarm rang on time") == .failed)
    }

    @Test("Nobody stops the backup sound: it stops by itself after 15 minutes")
    func backupEndsByItself() throws {
        var night = Simulation(.quick(start: start))
        night.alarmDelay = nil
        night.run(for: 30 * 60)

        let backup = try #require(night.record.backup)
        #expect(backup.stoppedAt == backup.started.time + 15 * 60)
        #expect(night.record.ending == .backup)
    }

    @Test("The backup sound test sets no alarm")
    func backupTest() {
        var night = Simulation(.backup(start: start))
        night.run(for: 10)
        #expect(night.alarms.isEmpty)

        night.run(until: night.record.plan.latest + 30)
        #expect(night.record.backup?.reason == .notSet)
        #expect(night.record.backup?.started.time == night.record.plan.latest + 10)

        night.tapStopOnBackupSound()
        night.run(for: 1)
        #expect(night.record.ending == .backup)
        #expect(night.report().verdict == .passed)
    }

    @Test("iOS loses the alarm: within a minute it's set again for the same time")
    func lostAlarmIsSetAgain() {
        var night = Simulation(.night(start: start, latest: start + 6 * 3600))
        night.run(for: 2 * 3600)
        let due = night.record.due
        night.iOSLosesAlarms()
        night.run(for: 60)

        #expect(night.actions.last?.action == .restoreAlarm(for: due))
        #expect(Array(night.alarms.values) == [due])
        night.run(until: due + 10)
        #expect(night.record.ending == .rang)
    }

    @Test("Setting a lost alarm again fails: it's tried every 10 seconds, then the backup sound plays")
    func lostAlarmCannotBeSetAgain() {
        var night = Simulation(.quick(start: start))
        night.iOSRefusesNewAlarms = true
        night.iOSLosesAlarms()
        night.run(for: 25)
        #expect(night.actions.count == 3)

        night.run(until: night.record.plan.latest + 11)
        #expect(night.record.backup?.reason == .gone)
    }

    // MARK: iOS doesn't say what the alarm is doing

    @Test("iOS answers with an error: the backup sound plays to be safe")
    func iOSAnswersWithAnError() {
        var night = Simulation(.quick(start: start))
        night.iOSAnswersWithAnError = true
        night.run(until: night.record.plan.latest + 11)
        #expect(night.record.backup?.reason == .unknown)
        #expect(night.record.ending == nil)
    }

    @Test("iOS never answers: the alarm is still replaced, and the backup sound still starts on time")
    func iOSNeverAnswers() throws {
        let plan = NightPlan.quick(start: start)
        let replacement = try #require(plan.replacement)
        var night = Simulation(plan)
        night.iOSAnswersAfter = nil
        night.run(until: plan.latest + 60)

        #expect(night.record.replaced?.time == replacement.at)
        #expect(night.record.due == replacement.newTime)
        #expect(night.record.backup?.reason == .unknown)
        #expect(night.record.backup?.started.time == replacement.newTime + 10)
        #expect(night.questions == 1)
    }

    @Test("iOS gets stuck while the alarm is due: the backup sound plays until it says that the alarm rings")
    func iOSIsStuckForAWhile() {
        var night = Simulation(.quick(start: start))
        night.sleeperStopsAlarmAfter = 3600
        night.run(until: night.record.plan.latest - 63)
        let due = night.record.due
        night.iOSAnswersAfter = 78
        night.run(for: 120)

        let started = night.record.backup?.started.time ?? .distantFuture
        #expect(started >= due + 10 && started <= due + 15)
        #expect(night.record.backup?.stoppedAt == night.record.rangAt)
        #expect(night.record.isRinging)
    }

    @Test("iOS takes 2 seconds for every answer: everything still works")
    func iOSAnswersSlowly() {
        var night = Simulation(.quick(start: start))
        night.iOSAnswersAfter = 2
        night.run(for: 10 * 60)

        #expect(night.record.replaced != nil)
        #expect(night.record.backup == nil)
        #expect(night.record.ending == .rang)
        #expect(night.report().verdict == .passed)
    }

    @Test("Until the alarm is due, iOS is asked about once a minute")
    func iOSIsNotAskedTooOften() {
        var night = Simulation(.night(start: start, latest: start + 6 * 3600))
        night.run(until: night.record.plan.latest - 6 * 60)
        #expect(night.questions > 340 && night.questions < 360)
    }

    @Test("Nothing happens after the end")
    func nothingAfterTheEnd() {
        var night = Simulation(.quick(start: start))
        night.run(for: 30)
        night.endByHand()
        night.run(for: 10 * 60)
        #expect(night.actions.isEmpty)
        #expect(night.report().verdict == .unclear)
    }

    // MARK: Closed and started again

    @Test("The app was closed when the alarm rang, and somebody opens it later: no sound")
    func openedAfterTheAlarm() {
        var night = Simulation(.quick(start: start))
        night.run(for: 90)
        night.appIsRunning = false
        night.run(until: night.record.due + 5 * 60)
        night.startApp(byHand: true)
        night.run(for: 60)

        #expect(night.record.backup == nil)
        #expect(night.record.ending == .missed)
        #expect(night.verdict("Alarm rang on time") == .unclear)
    }

    @Test("iOS starts the app again after the alarm should have rung: the backup sound plays")
    func startedAgainTooLate() {
        var night = Simulation(.quick(start: start))
        night.alarmDelay = nil
        night.run(for: 90)
        night.appIsRunning = false
        night.run(until: night.record.due + 5 * 60)
        night.startApp(byHand: false)
        night.run(for: 1)
        #expect(night.record.isBackupSounding)
        #expect(night.record.backup?.reason == .late)
    }

    @Test("Hours after the alarm, the backup sound stays off")
    func startedAgainHoursLater() {
        var night = Simulation(.quick(start: start))
        night.run(for: 90)
        night.appIsRunning = false
        night.run(for: 3 * 3600)
        night.startApp(byHand: false)
        night.run(for: 1)
        #expect(night.record.backup == nil)
        #expect(night.record.ending == .missed)
    }

    @Test("The alarm is stopped while the app is closed: no sound afterwards")
    func stoppedWhileClosed() {
        var night = Simulation(.quick(start: start))
        night.run(for: 90)
        night.appIsRunning = false
        night.run(until: night.record.due)
        night.tapStopOnAlarm()
        night.startApp(byHand: false)
        night.run(for: 60)
        #expect(night.record.backup == nil)
        #expect(night.record.ending == .rang)
        #expect(night.verdict("Alarm rang on time") == .unclear)
    }

    @Test("The restart test closes the app once, but only in the background")
    func restartTest() {
        var night = Simulation(.restart(start: start))
        night.phone = .open
        night.run(for: 70)
        #expect(night.appIsRunning)

        night.phone = .locked
        night.run(for: 1)
        #expect(!night.appIsRunning)
        #expect(night.verdict("iOS started the app again") == .failed)

        night.run(for: 3)
        night.startApp(byHand: false)
        night.run(for: 5 * 60)
        #expect(night.record.ending == .rang)
        #expect(night.report().verdict == .passed)
    }

    @Test("Opening the app by hand doesn't count as a restart by iOS")
    func restartTestOpenedByHand() {
        var night = Simulation(.restart(start: start))
        night.run(for: 80)
        night.startApp(byHand: true)
        night.run(for: 5 * 60)
        #expect(night.verdict("iOS started the app again") == .failed)
    }

    // MARK: Saving

    @Test("Everything survives being saved and loaded")
    func savedAndLoaded() throws {
        var night = Simulation(.quick(start: start))
        night.alarmDelay = 43
        night.run(for: 10 * 60)
        let data = try JSONEncoder().encode(night.record)
        #expect(try JSONDecoder().decode(NightRecord.self, from: data) == night.record)
    }

    @Test("Nights saved by version 0.1.0 can still be read")
    func savedByAnOlderVersion() throws {
        let json = """
            {
              "plan": {
                "kind": "night", "start": 800000020, "latest": 800023200, "setsAlarm": true,
                "replacement": { "at": 800003620, "newTime": 800022900 }
              },
              "fileName": "2026-12-30 22.10.00 night.csv",
              "alarm": { "id": "7C7C1D5B-3E0F-4C39-9D0B-0D4A3E1B7F10", "time": 800022900 },
              "replaceAskedAt": 800003620.4,
              "replaced": { "time": 800003621.1, "phone": "locked" },
              "replaceFailures": [],
              "sawItRing": true, "rangAt": 800022900.6, "stoppedAt": 800022910.2,
              "relaunches": [],
              "ending": "rang", "endedAt": 800022910.2
            }
            """
        let record = try JSONDecoder().decode(NightRecord.self, from: Data(json.utf8))
        #expect(record.plan.kind == .night)
        #expect(record.ending == .rang)
        #expect(record.sleep == nil)
        #expect(record.plan.sleepLength == nil)
    }
}
