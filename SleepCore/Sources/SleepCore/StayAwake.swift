import Foundation

/// Decides when silent audio has to keep the app awake because the band isn't doing it.
public struct StayAwake: Equatable, Sendable {
    public private(set) var needsSilentAudio = false

    private var lastReading: Date
    /// Since when readings have been arriving without a break.
    private var steadySince: Date

    public init(start: Date) {
        lastReading = start
        steadySince = start
    }

    public mutating func readingArrived(at time: Date) {
        if time.timeIntervalSince(lastReading) >= Tuning.silentAudioAfter {
            steadySince = time
        }
        lastReading = time
    }

    /// Call this about once a second.
    public mutating func update(at now: Date) {
        if now.timeIntervalSince(lastReading) >= Tuning.silentAudioAfter {
            needsSilentAudio = true
        } else if now.timeIntervalSince(steadySince) >= Tuning.silentAudioUntilSteadyFor {
            needsSilentAudio = false
        }
    }
}
