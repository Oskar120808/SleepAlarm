#if targetEnvironment(simulator)
import Foundation
import SleepCore

/// The tests in the simulator can't wait for a whole night. When they start the app with `-fakeNight`, it finds a night
/// on its disk that began hours ago, as if iOS had just closed the app. It isn't part of the app on the phone.
enum FakeNight {
    /// The sleeper wants 8 hours and fell asleep after 20 minutes. The alarm is due 3 to 4 minutes from now.
    static func prepareIfWanted(_ files: NightFiles) {
        guard ProcessInfo.processInfo.arguments.contains("-fakeNight"), !files.hasRunningNight else { return }

        let length: TimeInterval = 8 * 60 * 60
        let fellAsleep = Date.now.addingTimeInterval(3 * 60 - length)
        let start = fellAsleep.addingTimeInterval(-20 * 60)
        let latest = Date.now.addingTimeInterval(2 * 60 * 60).roundedUpToMinute
        let plan = NightPlan.sleep(start: start, latest: latest, length: length)
        let night = NightRecord(plan: plan, fileName: files.newFileName(for: plan))

        do {
            try files.saveRunning(night)
            let log = try files.log(night.fileName)
            for second in stride(from: 0, to: Int(Date.now.timeIntervalSince(start)), by: 5) {
                let time = start.addingTimeInterval(Double(second))
                let bpm = (time < fellAsleep ? 62 : 54) + second / 5 % 3 - 1
                try log.append(LogEntry(time: time, phone: .locked, content: .heartRate(bpm)))
            }
        } catch {
            fatalError("The made-up night couldn't be saved: \(error)")
        }
    }
}
#endif
