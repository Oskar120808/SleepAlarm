import Foundation
import Testing
@testable import SleepCore

/// Made-up heart rates. In these tests, 62 means awake and 54 asleep.
enum Sleeper {
    typealias HeartRate = (Int) -> Int?

    /// - Parameter changes: A minute, and the heart rate from then on. 0 means that the band is off the wrist,
    ///   and `nil` that nothing arrives.
    static func heartRate(_ changes: KeyValuePairs<Int, Int?>) -> HeartRate {
        let changes = changes.map { (second: $0.key * 60, bpm: $0.value) }
        return { second in
            guard let bpm = changes.last(where: { $0.second <= second })?.bpm else { return nil }
            return bpm == 0 ? 0 : bpm + wobble(second)
        }
    }

    /// A heart rate never stands still, and turning over makes it jump for a moment.
    private static func wobble(_ second: Int) -> Int {
        second % 600 < 20 ? 15 : [0, 1, -1, 2, 0, -2, 1, 0, -1, 1][second % 10]
    }
}

extension Simulation {
    var moves: Int {
        actions.count { if case .replaceAlarm = $0.action { true } else { false } }
    }
}

@Suite("Real nights: the alarm follows the sleep start")
struct SleepNightTests {
    let start = Simulation.start
    let length: TimeInterval = 8 * 3600

    /// The latest time is 10 hours away, so there's room for 8 hours of sleep.
    private func makeNight(_ changes: KeyValuePairs<Int, Int?>, usualBaseline: Double? = nil) -> Simulation {
        var night = Simulation(
            .sleep(start: start, latest: (start + 10 * 3600).roundedUpToMinute, length: length),
            usualBaseline: usualBaseline
        )
        night.heartRate = Sleeper.heartRate(changes)
        return night
    }

    private func expectAsleep(
        _ night: Simulation,
        after minutes: Double,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let found = try #require(night.record.sleep?.start, sourceLocation: sourceLocation)
        #expect(abs(found.timeIntervalSince(start) - minutes * 60) <= 60, sourceLocation: sourceLocation)
        #expect(night.record.due == (found + length).roundedUpToMinute, sourceLocation: sourceLocation)
    }

    @Test("Asleep after 15 or 60 minutes: the alarm rings 8 hours later", arguments: [15, 60])
    func fallsAsleep(after minutes: Int) throws {
        var night = makeNight([0: 62, minutes: 54])
        night.run(until: start + Double(minutes + 12) * 60)
        #expect(night.record.sleep?.start == nil)
        #expect(night.record.due == night.record.plan.latest)

        night.run(for: 60)
        try expectAsleep(night, after: Double(minutes))
        let due = night.record.due

        night.run(until: due + 10)
        #expect(night.record.due == due)
        #expect(night.record.rangAt == due)
        #expect(night.record.ending == .rang)
        #expect(night.moves == 1)
        #expect(night.verdict("Alarm moved") == .passed)
        #expect(night.report().verdict == .passed)
    }

    @Test("Never asleep: the alarm rings at the latest time")
    func neverAsleep() {
        var night = makeNight([0: 62])
        night.run(until: night.record.plan.latest + 10)
        #expect(night.record.sleep?.baseline?.tonight == 62)
        #expect(night.record.sleep?.start == nil)
        #expect(night.record.rangAt == night.record.plan.latest)
        #expect(night.record.ending == .rang)
        #expect(night.moves == 0)
        #expect(night.verdict("Alarm moved") == nil)
    }

    @Test("8 hours of sleep would end after the latest time: the alarm stays")
    func latestComesFirst() throws {
        let latest = (start + 6 * 3600).roundedUpToMinute
        var night = Simulation(.sleep(start: start, latest: latest, length: length))
        night.heartRate = Sleeper.heartRate([0: 62, 20: 54])
        night.run(until: latest + 10)
        #expect(night.record.sleep?.start != nil)
        #expect(night.record.rangAt == latest)
        #expect(night.moves == 0)
    }

    @Test("A false start: back to the latest time, then on with the search")
    func falseStart() throws {
        var night = makeNight([0: 62, 20: 54, 35: 62, 60: 54])
        night.run(until: start + 34 * 60)
        try expectAsleep(night, after: 20)

        night.run(until: start + 44 * 60)
        #expect(night.record.sleep?.start == nil)
        #expect(night.record.sleep?.falseStarts.count == 1)
        #expect(night.record.due == night.record.plan.latest)

        night.run(until: start + 75 * 60)
        try expectAsleep(night, after: 60)
        #expect(night.moves == 3)
        night.run(until: night.record.due + 10)
        #expect(night.record.ending == .rang)
    }

    @Test("Waking up later in the night changes nothing")
    func awakeAtNight() throws {
        var night = makeNight([0: 62, 20: 54, 75: 62, 120: 54, 300: 70])
        night.run(until: start + 6 * 3600)
        try expectAsleep(night, after: 20)
        #expect(night.record.sleep?.falseStarts.isEmpty == true)
        #expect(night.moves == 1)
    }

    // MARK: Without the band

    @Test("The band is taken off, or never sends anything: the alarm stays at the latest time", arguments: [
        [0: 62, 12: 0], [0: 62, 22: 0], [0: 0], [0: nil], [0: 62, 5: nil],
    ] as [KeyValuePairs<Int, Int?>])
    func bandRemoved(changes: KeyValuePairs<Int, Int?>) {
        var night = makeNight(changes)
        night.run(until: night.record.plan.latest + 10)
        #expect(night.record.sleep?.start == nil)
        #expect(night.record.rangAt == night.record.plan.latest)
        #expect(night.moves == 0)
    }

    @Test("The band is taken off after you fell asleep: the alarm stays where it is")
    func bandRemovedLater() throws {
        var night = makeNight([0: 62, 20: 54, 34: 0])
        night.run(until: start + 3 * 3600)
        try expectAsleep(night, after: 20)
        #expect(night.moves == 1)
    }

    @Test("A dropout of 10 minutes doesn't matter", arguments: [
        // While still awake
        ([0: 62, 12: nil, 22: 62, 40: 54], 40),
        // During the first minutes, which set the baseline
        ([0: 62, 4: nil, 14: 62, 40: 54], 40),
        // During the 10 minutes that prove it
        ([0: 62, 20: 54, 24: nil, 34: 54], 20),
        // Falling asleep during it can only be seen once the band is back
        ([0: 62, 15: nil, 25: 54], 25),
    ] as [(KeyValuePairs<Int, Int?>, Double)])
    func dropout(changes: KeyValuePairs<Int, Int?>, asleepAfter minutes: Double) throws {
        var night = makeNight(changes)
        night.run(until: start + 60 * 60)
        try expectAsleep(night, after: minutes)
        #expect(night.moves == 1)
    }

    @Test("After a dropout of 25 minutes, the 10 minutes start again")
    func longDropout() throws {
        var night = makeNight([0: 62, 20: 54, 25: nil, 50: 54])
        night.run(until: start + 70 * 60)
        try expectAsleep(night, after: 50)
    }

    // MARK: Compared with earlier nights

    @Test("Asleep within 4 minutes: only earlier nights show that the heart rate was too low from the start")
    func asleepDuringTheBaseline() throws {
        var first = makeNight([0: 62, 4: 54])
        first.run(until: start + 2 * 3600)
        #expect(first.record.sleep?.baseline?.isUnusual == false)
        #expect(first.record.due == first.record.plan.latest)

        var later = makeNight([0: 62, 4: 54], usualBaseline: 61)
        later.run(until: start + 2 * 3600)
        #expect(later.record.sleep?.baseline?.isUnusual == true)
        #expect(later.record.sleep?.baseline?.bpm == 61)
        try expectAsleep(later, after: 4)
    }

    @Test("Still up at first: earlier nights show that lying down isn't falling asleep")
    func stillUpDuringTheBaseline() throws {
        var night = makeNight([0: 75, 15: 62, 40: 54], usualBaseline: 61)
        night.run(until: start + 2 * 3600)
        try expectAsleep(night, after: 40)
        #expect(night.moves == 1)
    }

    @Test("The usual baseline needs 3 nights and forgets old ones")
    func usualBaseline() {
        let nights = [60, 64, 61].map { finishedNight(baseline: $0) }
        #expect(Baseline.usual(in: []) == nil)
        #expect(Baseline.usual(in: Array(nights.prefix(2))) == nil)
        #expect(Baseline.usual(in: nights) == 61)

        let recent = Array(repeating: finishedNight(baseline: 58), count: 14)
        let old = Array(repeating: finishedNight(baseline: 80), count: 30)
        #expect(Baseline.usual(in: recent + old) == 58)
    }

    @Test("A test during the day doesn't change the usual baseline")
    func shortNights() {
        let nights = [60, 64, 61].map { finishedNight(baseline: $0) }
        let naps = [95, 90, 92, 97].map { finishedNight(baseline: $0, after: 2) }
        #expect(Baseline.usual(in: naps) == nil)
        #expect(Baseline.usual(in: naps + nights) == 61)
    }

    private func finishedNight(baseline: Double, after hours: Double = 8) -> NightRecord {
        var findings = SleepFindings()
        findings.baseline = Baseline(tonight: baseline)
        var night = NightRecord(plan: .sleep(start: start, latest: start + 10 * 3600, length: length), fileName: "test.csv")
        night.sleepFindingsChanged(to: findings)
        night.end(.rang, at: start + hours * 3600)
        return night
    }

    // MARK: Midnight and clock changes

    /// The clocks go forward here on 28 March 2027 at 02:00, and back on 31 October 2027 at 03:00.
    @Test("Midnight and clock changes: 4 hours of sleep are always 4 real hours", arguments: [
        ([2027, 1, 15, 23, 50], [4, 11]),
        ([2027, 3, 27, 23, 10], [4, 31]),
        ([2027, 10, 30, 23, 10], [2, 31]),
    ])
    func clocks(bedtime: [Int], wakeUp: [Int]) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let start = try #require(calendar.date(from: DateComponents(
            year: bedtime[0], month: bedtime[1], day: bedtime[2], hour: bedtime[3], minute: bedtime[4]
        )))
        let latest = calendar.next(hour: 6, minute: 0, after: start)
        var night = Simulation(.sleep(start: start, latest: latest, length: 4 * 3600))
        night.heartRate = Sleeper.heartRate([0: 62, 20: 54])
        night.run(until: latest)

        let rangAt = try #require(night.record.rangAt)
        let time = calendar.dateComponents([.day, .hour, .minute], from: rangAt)
        #expect(time.day == calendar.component(.day, from: latest))
        #expect(time.hour == wakeUp[0])
        #expect(time.minute == wakeUp[1])
        #expect(night.record.ending == .rang)
    }

    // MARK: When iOS gets in the way

    @Test("iOS closes the app while you're falling asleep: the recording has the rest")
    func closedWhileFallingAsleep() throws {
        var night = makeNight([0: 62, 20: 54])
        night.run(until: start + 25 * 60)
        night.appIsRunning = false
        night.run(for: 2 * 60)
        night.startApp(byHand: false)
        night.run(until: start + 40 * 60)
        try expectAsleep(night, after: 20)
        #expect(night.moves == 1)
    }

    @Test("iOS closes the app hours later: the alarm isn't touched again")
    func closedLater() throws {
        var night = makeNight([0: 62, 20: 54, 120: 62])
        night.run(until: start + 3 * 3600)
        let due = night.record.due
        night.appIsRunning = false
        night.run(for: 60)
        night.startApp(byHand: false)
        night.run(until: due + 10)
        #expect(night.record.rangAt == due)
        #expect(night.moves == 1)
    }

    @Test("iOS refuses to move the alarm all night: once it works again, the alarm rings within minutes")
    func movedTooLate() throws {
        var night = makeNight([0: 62, 20: 54])
        night.run(until: start + 30 * 60)
        night.iOSRefusesNewAlarms = true
        night.run(until: start + 8.5 * 3600)
        #expect(night.record.sleep?.start != nil)
        #expect(night.record.due == night.record.plan.latest)
        #expect(night.verdict("Alarm moved") == .failed)

        night.iOSRefusesNewAlarms = false
        night.run(for: 8 * 60)
        #expect(night.record.ending == .rang)
    }

    @Test("iOS loses the alarm after it was moved: it's set again for the same time")
    func lostAfterMoving() throws {
        var night = makeNight([0: 62, 20: 54])
        night.run(until: start + 2 * 3600)
        let due = night.record.due
        #expect(due < night.record.plan.latest)
        night.iOSLosesAlarms()
        night.run(for: 60)
        #expect(Array(night.alarms.values) == [due])
    }
}

@Suite("Finding the sleep start")
struct SleepDetectorTests {
    let start = Simulation.start

    @Test("A recording that's read again leads to the same answer as the live heart rate")
    func readAgain() {
        let heartRate = Sleeper.heartRate([0: 62, 14: 54, 28: 62, 40: 54, 45: nil, 52: 54])
        let end = start + 70 * 60
        var live = SleepDetector(start: start)
        var file = [String]()
        for second in 1...(70 * 60) {
            let now = start + Double(second) + 0.123_456
            if let bpm = heartRate(second) {
                live.add(HeartRateReading(time: now, bpm: bpm))
                file.append(LogEntry(time: now, phone: .locked, content: .heartRate(bpm)).csvLine)
            }
            live.update(at: now)
        }
        #expect(live.findings.start != nil)
        #expect(live.findings.falseStarts.count == 1)

        let readings = LogEntry.entries(inCSV: file.joined(separator: "\n")).compactMap(\.reading)
        var again = SleepDetector(start: start, readings: readings)
        again.update(at: end)
        #expect(again.findings == live.findings)
    }

    @Test("One reading every 9 seconds is enough")
    func fewReadings() throws {
        let heartRate = Sleeper.heartRate([0: 62, 20: 54])
        var detector = SleepDetector(start: start)
        for second in stride(from: 1, to: 40 * 60, by: 9) {
            guard let bpm = heartRate(second) else { continue }
            detector.add(HeartRateReading(time: start + Double(second), bpm: bpm))
        }
        detector.update(at: start + 40 * 60)
        let found = try #require(detector.findings.start)
        #expect(abs(found.timeIntervalSince(start) - 20 * 60) <= 60)
    }

    @Test("A clock that jumps can't break anything")
    func clockJumps() {
        var detector = SleepDetector(start: start)
        for time in [-5, 10, 5, 400 * 24 * 3600, 20] as [TimeInterval] {
            detector.add(HeartRateReading(time: start + time, bpm: 60))
            detector.update(at: start + time)
        }
        #expect(detector.findings == SleepFindings())
    }

    @Test("The chart has one point a minute and leaves gaps open")
    func curve() {
        let heartRate = Sleeper.heartRate([0: 62, 20: nil, 40: 54])
        var detector = SleepDetector(start: start)
        for second in 0..<3600 {
            guard let bpm = heartRate(second) else { continue }
            detector.add(HeartRateReading(time: start + Double(second), bpm: bpm))
        }
        let curve = detector.curve
        #expect(curve.first == SleepDetector.Point(time: start, bpm: 62, part: 0))
        #expect(curve.contains { $0.time == start + 10 * 60 && $0.bpm == 62 })
        #expect(!curve.contains { $0.time > start + 21 * 60 && $0.time < start + 39 * 60 })
        #expect(curve.last?.bpm == 54)
        #expect(Set(curve.map(\.part)).count == 2)
        #expect(Set(curve.map(\.id)).count == curve.count)
    }

    @Test("The median")
    func median() {
        #expect([Double]().median == nil)
        #expect([3.0].median == 3)
        #expect([4.0, 1, 3].median == 3)
        #expect([4.0, 1, 3, 2].median == 2.5)
    }
}
