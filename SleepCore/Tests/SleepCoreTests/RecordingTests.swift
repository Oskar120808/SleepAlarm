import Foundation
import Testing
@testable import SleepCore

@Suite("Heart rate from the band")
struct HeartRateReadingTests {
    let time = Simulation.start

    @Test("The format the band uses: two bytes")
    func twoBytes() {
        #expect(HeartRateReading(packet: Data([0x01, 0x3C, 0x00]), time: time)?.bpm == 60)
        #expect(HeartRateReading(packet: Data([0x01, 0x04, 0x01]), time: time)?.bpm == 260)
    }

    @Test("The other format the standard allows: one byte")
    func oneByte() {
        #expect(HeartRateReading(packet: Data([0x00, 0x48]), time: time)?.bpm == 72)
        #expect(HeartRateReading(packet: Data([0x16, 0x48, 0x10, 0x03]), time: time)?.bpm == 72)
    }

    @Test("Zero means it's off the wrist")
    func offWrist() {
        #expect(HeartRateReading(packet: Data([0x01, 0x00, 0x00]), time: time)?.isOffWrist == true)
        #expect(HeartRateReading(packet: Data([0x01, 0x32, 0x00]), time: time)?.isOffWrist == false)
    }

    @Test("Incomplete data is ignored", arguments: [[], [0x00], [0x01], [0x01, 0x3C]] as [[UInt8]])
    func incomplete(bytes: [UInt8]) {
        #expect(HeartRateReading(packet: Data(bytes), time: time) == nil)
    }

    @Test("Part of a larger piece of data works too")
    func slice() {
        let packet = Data([0xFF, 0xFF, 0x01, 0x3C, 0x00]).dropFirst(2)
        #expect(HeartRateReading(packet: packet, time: time)?.bpm == 60)
    }
}

@Suite("How complete a recording is")
struct RecordingStatsTests {
    let start = Simulation.start

    @Test("Counts readings and finds the longest gap")
    func longestGap() {
        let seconds = [1, 2, 3, 10, 11, 12]
        let stats = RecordingStats(start: start, readings: seconds.map { HeartRateReading(time: start + Double($0), bpm: 60) })
        #expect(stats.readings == 6)
        #expect(stats.longestGap == DateInterval(start: start + 3, end: start + 10))
    }

    @Test("Silence at the beginning and the end counts too")
    func silenceAtBothEnds() {
        let reading = HeartRateReading(time: start + 20, bpm: 60)
        let stats = RecordingStats(start: start, readings: [reading])
        #expect(stats.longestGap.duration == 20)
        #expect(stats.ending(at: start + 30).longestGap.duration == 20)
        #expect(stats.ending(at: start + 100).longestGap == DateInterval(start: start + 20, end: start + 100))
    }

    @Test("Zeros count as off the wrist")
    func offWrist() {
        let stats = RecordingStats(start: start, readings: [60, 0, 0].map { HeartRateReading(time: start, bpm: $0) })
        #expect(stats.offWristReadings == 2)
    }
}

@Suite("The CSV file")
struct LogEntryTests {
    let time = Simulation.start + 0.25

    @Test("What's written can be read again", arguments: [
        LogEntry.Content.heartRate(57),
        .heartRate(0),
        .event(.started, detail: ""),
        .event(.alarmSet, detail: "Due at 04:30:00"),
        .event(.alarmProblem, detail: "An error, with \"quotes\", commas"),
    ])
    func roundTrip(content: LogEntry.Content) throws {
        let entry = LogEntry(time: time, phone: .locked, content: content)
        let copy = try #require(LogEntry(csvLine: entry.csvLine))
        #expect(copy.content == content)
        #expect(copy.phone == .locked)
        #expect(abs(copy.time.timeIntervalSince(time)) < 0.002)
    }

    @Test("Every line has as many columns as the header")
    func columns() {
        let heartRate = LogEntry(time: time, phone: .open, content: .heartRate(57)).csvLine
        let event = LogEntry(time: time, phone: .open, content: .event(.started, detail: "Test")).csvLine
        #expect(LogEntry.csvHeader.split(separator: ",").count == 5)
        #expect(heartRate.filter { $0 == "," }.count == 4)
        #expect(event.filter { $0 == "," }.count == 4)
        #expect(heartRate.hasSuffix(",heart_rate,57,open,"))
        #expect(event.hasSuffix(",started,,open,Test"))
    }

    @Test("Line breaks in an error message don't break the file")
    func lineBreaks() {
        let line = LogEntry(time: time, phone: .open, content: .event(.alarmProblem, detail: "One\nTwo\r\nThree")).csvLine
        #expect(line.hasSuffix(",One Two Three"))
    }

    @Test("Both sides of a clock change are read correctly")
    func clockChange() throws {
        let before = try #require(LogEntry(csvLine: "2027-10-31T02:59:59.000+02:00,heart_rate,50,locked,"))
        let after = try #require(LogEntry(csvLine: "2027-10-31T02:00:00.000+01:00,heart_rate,50,locked,"))
        #expect(after.time.timeIntervalSince(before.time) == 1)
    }

    @Test("Lines that were cut off are skipped")
    func damagedFile() {
        let good = LogEntry(time: time, phone: .locked, content: .heartRate(57)).csvLine
        let text = [LogEntry.csvHeader, good, "2027-10-31T02:5", "", good, "nonsense,,,,"].joined(separator: "\n")
        #expect(LogEntry.entries(inCSV: text).count == 2)
    }
}
