import Foundation

/// One heart rate value from the band.
public struct HeartRateReading: Equatable, Sendable {
    public let time: Date
    public let bpm: Int

    public init(time: Date, bpm: Int) {
        self.time = time
        self.bpm = bpm
    }

    /// Reads a value of the standard Bluetooth characteristic "Heart Rate Measurement" (0x2A37).
    /// The lowest bit of the first byte says whether the heart rate takes up one byte or two.
    public init?(packet: Data, time: Date) {
        let bytes = [UInt8](packet)
        guard let flags = bytes.first else { return nil }

        if flags & 1 == 0 {
            guard bytes.count >= 2 else { return nil }
            self.init(time: time, bpm: Int(bytes[1]))
        } else {
            guard bytes.count >= 3 else { return nil }
            self.init(time: time, bpm: Int(bytes[1]) | Int(bytes[2]) << 8)
        }
    }

    /// The band sends 0 when it isn't on a wrist.
    public var isOffWrist: Bool { bpm == 0 }
}
