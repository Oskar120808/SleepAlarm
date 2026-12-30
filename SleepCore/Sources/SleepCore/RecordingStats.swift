import Foundation

/// How complete a recording is.
public struct RecordingStats: Codable, Equatable, Sendable {
    public private(set) var readings = 0
    public private(set) var offWristReadings = 0
    public private(set) var lastReading: Date?
    public private(set) var longestGap: DateInterval

    private let start: Date

    public init(start: Date, readings: [HeartRateReading] = []) {
        self.start = start
        longestGap = DateInterval(start: start, duration: 0)
        for reading in readings {
            add(reading)
        }
    }

    public mutating func add(_ reading: HeartRateReading) {
        measureGap(until: reading.time)
        readings += 1
        if reading.isOffWrist {
            offWristReadings += 1
        }
        lastReading = reading.time
    }

    /// The same numbers, with the silence after the last reading counted too.
    public func ending(at end: Date) -> RecordingStats {
        var copy = self
        copy.measureGap(until: end)
        return copy
    }

    private mutating func measureGap(until time: Date) {
        let from = lastReading ?? start
        guard time.timeIntervalSince(from) > longestGap.duration else { return }
        longestGap = DateInterval(start: from, end: time)
    }
}
