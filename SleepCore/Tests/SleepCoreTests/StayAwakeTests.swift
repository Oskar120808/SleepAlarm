import Foundation
import Testing
@testable import SleepCore

@Suite("Silent audio")
struct StayAwakeTests {
    let start = Simulation.start

    /// Runs second by second. The band sends a reading in every second for which `hasReading` is true.
    func secondsWithSilentAudio(_ seconds: Int, hasReading: (Int) -> Bool) -> [Int] {
        var stayAwake = StayAwake(start: start)
        return (1...seconds).filter { second in
            let now = start + Double(second)
            if hasReading(second) { stayAwake.readingArrived(at: now) }
            stayAwake.update(at: now)
            return stayAwake.needsSilentAudio
        }
    }

    @Test("Stays off while the band sends readings")
    func bandWorks() {
        #expect(secondsWithSilentAudio(3600) { _ in true }.isEmpty)
        #expect(secondsWithSilentAudio(3600) { $0 % 3 == 0 }.isEmpty)
    }

    @Test("Starts after 5 seconds without the band, and stays on")
    func bandRemoved() {
        let seconds = secondsWithSilentAudio(3600) { $0 <= 100 }
        #expect(seconds == Array(105...3600))
    }

    @Test("Bridges a 10-minute dropout, then stops once the band is steady again")
    func dropout() {
        let seconds = secondsWithSilentAudio(3600) { $0 <= 100 || $0 >= 700 }
        #expect(seconds == Array(105..<760))
    }

    @Test("Starts when the band never sends anything")
    func neverAnyReading() {
        #expect(secondsWithSilentAudio(20) { _ in false } == Array(5...20))
    }
}
