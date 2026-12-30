import Foundation
import Testing
@testable import SleepCore

@Suite("Planning alarms")
struct NightPlanTests {
    /// The clocks go forward here on 28 March 2027 at 02:00, and back on 31 October 2027 at 03:00.
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute, second: second
        ))!
    }

    // MARK: The next time the clock shows 04:30

    @Test("Before midnight, it's tomorrow")
    func beforeMidnight() {
        #expect(calendar.next(hour: 4, minute: 30, after: date(2027, 1, 15, 22, 10)) == date(2027, 1, 16, 4, 30))
    }

    @Test("After midnight, it's today")
    func afterMidnight() {
        #expect(calendar.next(hour: 4, minute: 30, after: date(2027, 1, 16, 0, 5)) == date(2027, 1, 16, 4, 30))
    }

    @Test("At exactly that time, it's tomorrow")
    func exactlyThen() {
        #expect(calendar.next(hour: 4, minute: 30, after: date(2027, 1, 16, 4, 30)) == date(2027, 1, 17, 4, 30))
    }

    @Test("New Year's Eve")
    func newYear() {
        #expect(calendar.next(hour: 0, minute: 0, after: date(2026, 12, 31, 23, 59, 59)) == date(2027, 1, 1, 0, 0))
    }

    @Test("When the clocks go forward, the night is an hour shorter")
    func clocksGoForward() {
        let start = date(2027, 3, 27, 23, 0)
        let end = calendar.next(hour: 4, minute: 30, after: start)
        #expect(end.timeIntervalSince(start) == 4.5 * 3600)
        #expect(calendar.component(.hour, from: end) == 4)
    }

    @Test("A time that's skipped becomes the first moment after the jump")
    func skippedTime() {
        let start = date(2027, 3, 27, 23, 0)
        #expect(calendar.next(hour: 2, minute: 30, after: start) == date(2027, 3, 28, 3, 0))
    }

    @Test("When the clocks go back, the night is an hour longer")
    func clocksGoBack() {
        let start = date(2027, 10, 30, 23, 0)
        let end = calendar.next(hour: 4, minute: 30, after: start)
        #expect(end.timeIntervalSince(start) == 6.5 * 3600)
    }

    @Test("A time that comes twice is the first one")
    func repeatedTime() {
        let start = date(2027, 10, 30, 23, 0)
        #expect(calendar.next(hour: 2, minute: 30, after: start).timeIntervalSince(start) == 3.5 * 3600)
    }

    // MARK: The tests

    @Test("Alarms ring on whole minutes, and the new one is always earlier")
    func wholeMinutes() throws {
        let start = date(2027, 1, 15, 14, 0, 20)

        let quick = NightPlan.quick(start: start)
        #expect(quick.replacement?.at == date(2027, 1, 15, 14, 1, 20))
        #expect(quick.replacement?.newTime == date(2027, 1, 15, 14, 4))
        #expect(quick.latest == date(2027, 1, 15, 14, 5))

        let locked = NightPlan.locked(start: start)
        #expect(locked.replacement?.at == date(2027, 1, 15, 14, 15, 20))
        #expect(locked.replacement?.newTime == date(2027, 1, 15, 14, 31))
        #expect(locked.latest == date(2027, 1, 15, 14, 32))

        #expect(NightPlan.backup(start: start).latest == date(2027, 1, 15, 14, 3))
        #expect(NightPlan.restart(start: start).latest == date(2027, 1, 15, 14, 4))
    }

    @Test("A real night starts with an alarm at the latest time")
    func sleep() {
        let start = date(2027, 1, 15, 22, 0)
        let latest = date(2027, 1, 16, 4, 30)
        let length: TimeInterval = 8 * 3600
        let plan = NightPlan.sleep(start: start, latest: latest, length: length)
        #expect(plan.kind.isWholeNight)
        #expect(plan.latest == latest)
        #expect(plan.sleepLength == length)
        #expect(plan.setsAlarm)
        #expect(plan.replacement == nil)
        #expect(!NightPlan.Kind.tests.contains(.sleep))
    }

    @Test("The full night test replaces its alarm after an hour")
    func night() {
        let start = date(2027, 1, 15, 22, 0)
        let latest = date(2027, 1, 16, 4, 30)
        let plan = NightPlan.night(start: start, latest: latest)
        #expect(plan.latest == latest)
        #expect(plan.replacement?.at == start + 3600)
        #expect(plan.replacement?.newTime == date(2027, 1, 16, 4, 25))
    }

    @Test("A short night replaces it halfway, a very short one doesn't")
    func shortNight() {
        let start = date(2027, 1, 15, 22, 0)
        #expect(NightPlan.night(start: start, latest: start + 3600).replacement?.at == start + 1800)
        #expect(NightPlan.night(start: start, latest: start + 900).replacement == nil)
    }
}
