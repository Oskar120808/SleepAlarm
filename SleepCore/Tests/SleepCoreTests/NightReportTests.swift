import Foundation
import Testing
@testable import SleepCore

@Suite("The result of a test")
struct NightReportTests {
    let start = Simulation.start
    let title = "Heart rate recorded"

    func stats(gap: TimeInterval) -> RecordingStats {
        RecordingStats(start: start, readings: [
            HeartRateReading(time: start + 1, bpm: 60),
            HeartRateReading(time: start + 1 + gap, bpm: 60),
        ])
    }

    @Test("A long gap in the heart rate fails a test")
    func gaps() {
        let test = Simulation(.locked(start: start))
        #expect(test.verdict(title, stats: stats(gap: 30)) == .passed)
        #expect(test.verdict(title, stats: stats(gap: 31)) == .failed)
        #expect(test.verdict(title, stats: RecordingStats(start: start)) == .failed)
    }

    @Test("A night may have a gap of 10 minutes")
    func gapsAtNight() {
        let night = Simulation(.night(start: start, latest: start + 6 * 3600))
        #expect(night.verdict(title, stats: stats(gap: 600)) == .passed)
        #expect(night.verdict(title, stats: stats(gap: 601)) == .failed)
    }

    @Test("Ending it before the alarm rings is fine for a night, but a test then shows nothing")
    func endedEarly() {
        for plan in [NightPlan.sleep(start: start, latest: start + 6 * 3600, length: 8 * 3600), .locked(start: start)] {
            var night = Simulation(plan)
            night.run(for: 10 * 60)
            night.endByHand()
            #expect(night.verdict("Alarm rang on time") == (plan.kind == .sleep ? nil : .unclear))
            #expect(night.report().verdict == (plan.kind == .sleep ? .passed : .unclear))
        }
    }

    @Test("The backup sound test doesn't need the band")
    func backupTestWithoutBand() {
        #expect(Simulation(.backup(start: start)).verdict(title) == nil)
    }

    @Test("Replacing the alarm while the app is open proves nothing about the background")
    func replacedWhileOpen() {
        var test = Simulation(.quick(start: start))
        test.phone = .open
        test.run(for: 10 * 60)
        #expect(test.verdict("Alarm replaced in the background") == .unclear)
        #expect(test.verdict("Alarm rang on time") == .passed)
        #expect(test.report().verdict == .unclear)
    }

    @Test("Asking for a new alarm without ever getting an answer is a failure")
    func noAnswer() throws {
        let plan = NightPlan.quick(start: start)
        var record = NightRecord(plan: plan, fileName: "test.csv")
        record.askedForNewAlarm(at: try #require(plan.replacement).at)
        record.end(.cancelled, at: plan.latest)
        let report = NightReport(record: record, stats: stats(gap: 1)) { _ in "12:00" }
        let check = try #require(report.checks.first { $0.title == "Alarm replaced in the background" })
        #expect(check.verdict == .failed)
        #expect(check.detail.contains("never answered"))
    }

    @Test("A backup sound that starts late fails")
    func lateBackup() {
        let plan = NightPlan.backup(start: start)
        for (delay, verdict) in [(10.0, NightReport.Verdict.passed), (15, .passed), (16, .failed)] {
            var record = NightRecord(plan: plan, fileName: "test.csv")
            record.backupStarted(.notSet, at: Moment(time: plan.latest + delay, phone: .locked))
            let report = NightReport(record: record, stats: stats(gap: 1)) { _ in "12:00" }
            #expect(report.verdict == verdict)
        }
    }

    @Test("A closed app is mentioned in every test")
    func closedDuringATest() {
        var test = Simulation(.locked(start: start))
        test.run(for: 600)
        test.appIsRunning = false
        test.run(for: 5)
        test.startApp(byHand: false)
        test.run(for: 40 * 60)
        #expect(test.record.ending == .rang)
        #expect(test.verdict("App kept running") == .unclear)
    }
}

@Suite("Sounds")
struct WaveFileTests {
    @Test("The sizes in the header match the file")
    func header() {
        for file in [WaveFile.silence, WaveFile.beeps] {
            let bytes = [UInt8](file)
            func number(at offset: Int) -> Int {
                (0..<4).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
            }
            #expect(String(decoding: bytes[0..<4], as: UTF8.self) == "RIFF")
            #expect(String(decoding: bytes[8..<16], as: UTF8.self) == "WAVEfmt ")
            #expect(number(at: 4) == bytes.count - 8)
            #expect(number(at: 24) == 44_100)
            #expect(number(at: 40) == bytes.count - 44)
        }
    }

    @Test("Silence is silent and the beeps are as loud as possible")
    func loudness() {
        #expect(WaveFile.silence.dropFirst(44).allSatisfy { $0 == 0 })
        let samples = [UInt8](WaveFile.beeps.dropFirst(44))
        let loudest = stride(from: 0, to: samples.count, by: 2)
            .map { abs(Int(Int16(bitPattern: UInt16(samples[$0]) | UInt16(samples[$0 + 1]) << 8))) }
            .max()
        #expect(loudest == Int(Int16.max))
    }
}
