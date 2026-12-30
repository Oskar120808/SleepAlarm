import Foundation
import Observation
import SleepCore
import UIKit

/// Runs a test or a night. It asks `NightRecord` what has to happen next and makes it happen,
/// also while the phone is locked.
@Observable
final class NightController {
    static let shared = NightController()

    let band = HeartRateMonitor()
    let permissions = Permissions()

    /// The test or night that's running now.
    private(set) var record: NightRecord?
    private(set) var stats = RecordingStats(start: .now)
    private(set) var isStarting = false
    /// Why a night or a test couldn't start, or why something can't be saved.
    private(set) var problem: String?

    private(set) var results: [FinishedNight] = []
    /// A result that hasn't been looked at yet.
    var newResult: FinishedNight?

    private let files = NightFiles()
    private let sound = SoundPlayer()
    @ObservationIgnored private var log: NightLog?
    @ObservationIgnored private var detector: SleepDetector?
    @ObservationIgnored private var stayAwake = StayAwake(start: .now)
    @ObservationIgnored private var soundProblem: String?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var questions: Task<Void, Never>?
    @ObservationIgnored private var extraTime: ExtraTime?

    private let launchedAt = Date.now
    @ObservationIgnored private var wasOpened = false
    @ObservationIgnored private var hasAskedForAlarms = false
    private static let seenNightKey = "seenNight"

    @ObservationIgnored private var alarmWatch = AlarmWatch()
    @ObservationIgnored private var alarmProblem: String?
    @ObservationIgnored private var isChangingAlarm = false

    private init() {}

    private var phone: PhoneState {
        let app = UIApplication.shared
        guard app.applicationState == .background else { return .open }
        return app.isProtectedDataAvailable ? .background : .locked
    }
}

// MARK: - Opening and closing the app

extension NightController {
    /// iOS may have started the app in the background, with nobody looking at the screen.
    func appLaunched() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        BackupNotification.prepare()
        band.onReading = { [weak self] in self?.received($0) }
        band.onEvent = { [weak self] in self?.note($0, $1) }

        #if targetEnvironment(simulator)
        FakeNight.prepareIfWanted(files)
        #endif

        results = files.finishedNights()
        if let saved = files.runningNight() {
            resume(saved)
        } else if let last = results.first, last.record.plan.kind == .sleep,
                  last.id != UserDefaults.standard.string(forKey: Self.seenNightKey) {
            // iOS may have closed the app after the alarm, before anybody looked.
            newResult = last
        }
    }

    func appOpened() {
        extraTime?.end()
        if !wasOpened {
            wasOpened = true
            // Opening the app also starts it in the background first, but then it's on screen right away.
            if record?.relaunches.last != nil, Date.now.timeIntervalSince(launchedAt) < 5 {
                record?.lastRelaunchWasByHand()
                note(.appLaunched, "Opened by hand")
                save()
            }
        }
        if record == nil, !isStarting {
            // The media volume is only up to date after this.
            sound.prepare()
            // An alarm without a night is a leftover.
            if !files.hasRunningNight {
                cancelAllAlarms()
            }
        }

        // The band must never have to wait for an answer that has nothing to do with it.
        if hasAskedForAlarms {
            band.start()
        }
        // Each question makes the app briefly inactive, so this can be called again before the last answer.
        guard questions == nil else { return }
        questions = Task {
            await permissions.askForAlarms()
            hasAskedForAlarms = true
            if UIApplication.shared.applicationState != .background {
                // This is what asks for Bluetooth the first time.
                band.start()
            }
            while band.isWaitingForPermission {
                try? await Task.sleep(for: .seconds(0.5))
            }
            await permissions.askForNotifications()
            questions = nil
        }
    }

    func appWentToBackground() {
        extraTime?.end()
        if record == nil, !isStarting {
            sound.stop()
            band.stop()
        } else {
            // From here on the band wakes the app with every reading. This bridges the time until the next one.
            extraTime = ExtraTime("Keep the night going")
        }
    }

    /// Carries on with a night after iOS closed the app.
    private func resume(_ saved: NightRecord) {
        let readings = files.readings(of: saved.fileName)
        record = saved
        stats = RecordingStats(start: saved.plan.start, readings: readings)
        detector = newDetector(for: saved.plan, readings: readings)
        stayAwake = StayAwake(start: .now)
        openLog(saved.fileName)
        record?.appRelaunched(at: Moment(time: .now, phone: phone))
        note(.appLaunched, AppInfo.summary)
        save()
        band.start()
        startTicking()
    }
}

// MARK: - What the user does

extension NightController {
    func start(_ plan: NightPlan) async {
        guard record == nil, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        problem = nil
        sound.stop()
        await AlarmClock.cancelAll()

        var new = NightRecord(plan: plan, fileName: files.newFileName(for: plan))
        do {
            if plan.setsAlarm {
                let alarm = NightRecord.Alarm(time: plan.latest)
                try await AlarmClock.set(alarm, title: plan.kind.alarmTitle)
                new.alarmWasSet(alarm)
            }
            try files.saveRunning(new)
        } catch {
            cancelAllAlarms()
            problem = "\(plan.kind == .sleep ? "The night" : "The test") couldn't start. \(describe(error))"
            return
        }

        record = new
        stats = RecordingStats(start: plan.start)
        detector = newDetector(for: plan)
        stayAwake = StayAwake(start: .now)
        openLog(new.fileName)
        let settings = plan.sleepLength.map { "sleep length \(duration($0)), latest \(clock(plan.latest))" }
        let details = [plan.kind.rawValue, settings, AppInfo.summary, AppInfo.power, sound.summary, "band \(band.summary)"]
        note(.started, details.compactMap { $0 }.joined(separator: "; "))
        note(.alarmSet, new.alarm.map { "Due at \(clock($0.time))" } ?? "No alarm, on purpose")
        band.start()
        startTicking()
    }

    /// The Stop button in the app or in the notification. Whoever taps it is awake.
    func stopRinging() {
        guard let record, record.isRinging || record.isBackupSounding else { return }
        if record.isBackupSounding {
            self.record?.backupStopped(at: .now)
            note(.backupStopped, "By hand")
        }
        if record.isRinging {
            self.record?.alarmWasStopped(at: .now)
            note(.alarmStopped, "In the app")
        }
        cancelAllAlarms()
        save()
        step()
    }

    /// The Stop button of the alarm itself. iOS starts the app for this if it isn't running.
    func alarmWasStopped(id: String) {
        guard let record, record.alarm?.id.uuidString == id, record.stoppedAt == nil else { return }
        self.record?.alarmWasStopped(at: .now)
        note(.alarmStopped, "With its Stop button")
        save()
        step()
    }

    func endByHand() {
        guard record != nil else { return }
        cancelAllAlarms()
        finish(.cancelled)
    }

    func playBackupSoundBriefly() {
        guard record == nil else { return }
        try? sound.play(.backup)
        Task {
            try? await Task.sleep(for: .seconds(3))
            guard record == nil else { return }
            sound.stop()
            sound.prepare()
        }
    }

    /// The result is on screen, so it doesn't have to come up again at the next start.
    func wasSeen(_ night: FinishedNight) {
        UserDefaults.standard.set(night.id, forKey: Self.seenNightKey)
    }

    /// Also goes into the recording, so that has everything that's needed to improve the detection.
    func setGoogleSleepStart(_ time: Date, of night: FinishedNight) {
        guard let index = results.firstIndex(where: { $0.id == night.id }) else { return }
        results[index].googleSleepStart = time
        let detail = time.formatted(Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: .autoupdatingCurrent))
        do {
            try files.save(results[index])
            try files.log(night.record.fileName)
                .append(LogEntry(time: .now, phone: phone, content: .event(.googleSleepStart, detail: detail)))
        } catch {
            problem = "The time couldn't be saved. \(describe(error))"
        }
    }

    func detectSleep(in night: FinishedNight) async -> SleepDetector {
        await NightFiles.detectSleep(in: url(of: night), from: night.record.plan.start, to: night.record.endedAt ?? .now)
    }

    func url(of night: FinishedNight) -> URL {
        files.url(of: night.record.fileName)
    }

    func events(of night: FinishedNight) -> [LogEntry] {
        files.events(of: night.record.fileName)
    }
}

// MARK: - The night itself

extension NightController {
    private func startTicking() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.step()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func received(_ reading: HeartRateReading) {
        guard record != nil else { return }
        stats.add(reading)
        detector?.add(reading)
        stayAwake.readingArrived(at: reading.time)
        append(LogEntry(time: reading.time, phone: phone, content: .heartRate(reading.bpm)))
        step()
    }

    /// Runs about once a second, with every reading, and when iOS has said something about the alarm.
    private func step() {
        updateSleep()
        // One thing can lead to the next. The limit only makes sure that a mistake can't go on forever.
        for _ in 0..<10 {
            guard
                let record,
                let sighting = lookAtAlarm(),
                let action = record.nextAction(at: .now, alarm: sighting, phone: phone),
                perform(action)
            else { break }
        }
        guard record != nil else { return }
        updateSound()
        band.reconnectIfSilent()
    }

    /// The tests don't look for sleep.
    private func newDetector(for plan: NightPlan, readings: [HeartRateReading] = []) -> SleepDetector? {
        guard plan.sleepLength != nil else { return nil }
        let earlier = results.compactMap { $0.record.sleep?.baseline }
        return SleepDetector(start: plan.start, usualBaseline: Baseline.usual(in: earlier), readings: readings)
    }

    /// Takes over what the heart rate says about falling asleep. The alarm follows from that.
    private func updateSleep() {
        guard let record, record.rangAt == nil, detector != nil else { return }
        detector?.update(at: .now)
        guard let new = detector?.findings, new != record.sleep else { return }

        let old = record.sleep ?? SleepFindings()
        self.record?.sleepFindingsChanged(to: new)
        if let baseline = new.baseline, old.baseline == nil {
            let usual = baseline.usual.map { ", usually \(bpm($0))" } ?? ""
            note(.baseline, "\(bpm(baseline.tonight)) tonight\(usual). Asleep at \(bpm(baseline.asleepBelow)) or less")
        }
        if new.falseStarts.count > old.falseStarts.count, let wrong = new.falseStarts.last {
            note(.falseStart, "Awake again, so not asleep since \(clock(wrong))")
        }
        if let start = new.start, start != old.start {
            note(.fellAsleep, "Asleep since \(clock(start))")
        }
        save()
    }

    /// What iOS says about the alarm, or `nil` while it's still thinking. When it answers, `step()` runs again.
    private func lookAtAlarm() -> AlarmSighting? {
        guard let alarm = record?.alarm else { return .gone }
        let now = Date.now
        if alarmWatch.shouldAsk(about: alarm.id, at: now) {
            alarmWatch.asked(at: now)
            Task { await ask(about: alarm, at: now) }
        }
        return alarmWatch.sighting(of: alarm.id, at: now)
    }

    private func ask(about alarm: NightRecord.Alarm, at start: Date) async {
        var sighting = AlarmSighting.unknown
        var others = [UUID]()
        do {
            let alarms = try await AlarmClock.alarms()
            let state = alarms.first { $0.id == alarm.id }?.state
            sighting = state == nil ? .gone : state == .alerting ? .ringing : .scheduled
            others = alarms.map(\.id).filter { $0 != alarm.id }
            alarmProblem = nil
        } catch {
            let text = "iOS didn't say which alarms are set. \(describe(error))"
            if text != alarmProblem { note(.alarmProblem, text) }
            alarmProblem = text
        }
        let now = Date.now
        alarmWatch.answered(sighting, about: alarm, at: now)
        let seconds = now.timeIntervalSince(start)
        if seconds >= Tuning.alarmAnswerLimit {
            note(.alarmProblem, "iOS took \(Int(seconds)) seconds to say which alarms are set")
        }

        // Any other alarm is a leftover, unless the alarm is changing or has changed since iOS made that list.
        if sighting == .scheduled, record?.alarm?.id == alarm.id, !isChangingAlarm {
            for id in others { try? await AlarmClock.cancel(id) }
        }
        step()
    }

    /// Doesn't wait for iOS, but makes sure that there's time for it.
    private func cancelAllAlarms() {
        let extraTime = ExtraTime("Cancel the alarm")
        Task {
            await AlarmClock.cancelAll()
            extraTime.end()
        }
    }

    /// Returns whether there may be something else to do right away.
    private func perform(_ action: NightAction) -> Bool {
        let now = Date.now
        switch action {
        case .replaceAlarm(let time):
            changeAlarm { await self.replaceAlarm(with: time) }
            return false
        case .restoreAlarm(let time):
            changeAlarm { await self.restoreAlarm(for: time) }
            return false
        case .noteRinging:
            record?.alarmStartedRinging(at: now)
            note(.alarmRinging)
        case .noteStopped:
            record?.alarmWasStopped(at: now)
            note(.alarmStopped)
        case .startBackup(let reason):
            record?.backupStarted(reason, at: Moment(time: now, phone: phone))
            note(.backupStarted, "\(reason.rawValue); \(sound.summary)")
            BackupNotification.show(reason)
        case .stopBackup:
            record?.backupStopped(at: now)
            note(.backupStopped)
            BackupNotification.remove()
        case .closeApp:
            record?.appClosedItself(at: now)
            note(.appClosing, "On purpose, for the restart test")
            save()
            // Ends the app at once, the way iOS does when it needs the memory.
            kill(getpid(), SIGKILL)
            return false
        case .finish(let ending):
            finish(ending)
            return false
        }
        save()
        return true
    }

    private func finish(_ ending: NightRecord.Ending) {
        guard var ended = record else { return }
        let now = Date.now
        ended.end(ending, at: now)
        note(.ended, "\(ending.rawValue); \(AppInfo.power)")

        ticker?.cancel()
        sound.stop()
        BackupNotification.remove()
        // Only the recording up to the alarm matters.
        let result = FinishedNight(record: ended, stats: stats.ending(at: min(now, ended.due)))
        do {
            try files.finish(result)
        } catch {
            problem = "The result couldn't be saved. \(describe(error))"
        }
        results.insert(result, at: 0)
        newResult = result
        record = nil
        detector = nil
        log = nil
        if phone == .open {
            sound.prepare()
        } else {
            band.stop()
        }
    }

    /// Plays whatever is needed right now. This runs every second, so a sound that was cut off starts again.
    private func updateSound() {
        guard let record else { return }
        stayAwake.update(at: .now)
        let before = sound.track
        do {
            if record.isBackupSounding {
                try sound.play(.backup)
            } else if stayAwake.needsSilentAudio {
                try sound.play(.silence)
            } else {
                sound.stop()
            }
            soundProblem = nil
        } catch {
            let text = describe(error)
            if text != soundProblem {
                soundProblem = text
                note(.soundProblem, text)
            }
        }
        if sound.track == .silence, before != .silence {
            note(.silentAudioOn)
        } else if before == .silence, sound.track != .silence {
            note(.silentAudioOff)
        }
    }
}

// MARK: - Changing the alarm

extension NightController {
    private func changeAlarm(_ work: @escaping @MainActor () async -> Void) {
        guard !isChangingAlarm else { return }
        isChangingAlarm = true
        let extraTime = ExtraTime("Change the alarm")
        Task {
            await work()
            isChangingAlarm = false
            step()
            extraTime.end()
        }
    }

    /// Sets the new alarm before it touches the old one, so there's always at least one.
    private func replaceAlarm(with time: Date) async {
        guard let record, let old = record.alarm else { return }
        self.record?.askedForNewAlarm(at: .now)
        save()

        let new = NightRecord.Alarm(time: time)
        do {
            try await AlarmClock.set(new, title: record.plan.kind.alarmTitle)
        } catch {
            let text = describe(error)
            self.record?.replacingFailed(text, at: .now)
            note(.alarmProblem, "The new alarm couldn't be set. \(text)")
            save()
            return
        }

        // The night may have ended while iOS was busy.
        guard self.record?.alarm?.id == old.id else {
            try? await AlarmClock.cancel(new.id)
            return
        }
        self.record?.alarmWasReplaced(by: new, at: Moment(time: .now, phone: phone))
        note(.alarmReplaced, "Due at \(clock(time)) instead of \(clock(old.time))")
        save()
        do {
            try await AlarmClock.cancel(old.id)
        } catch {
            note(.alarmProblem, "The old alarm couldn't be cancelled. \(describe(error))")
        }
    }

    private func restoreAlarm(for time: Date) async {
        guard let record else { return }
        let alarm = NightRecord.Alarm(time: time)
        do {
            try await AlarmClock.set(alarm, title: record.plan.kind.alarmTitle)
        } catch {
            let text = describe(error)
            if text != record.restoreFailure?.text {
                note(.alarmProblem, "The alarm is gone and couldn't be set again. \(text)")
            }
            self.record?.restoringFailed(text, at: .now)
            save()
            return
        }

        guard self.record?.fileName == record.fileName else {
            try? await AlarmClock.cancel(alarm.id)
            return
        }
        self.record?.alarmWasSet(alarm)
        note(.alarmSet, "iOS had lost it. Due at \(clock(time)) again")
        save()
    }
}

// MARK: - Writing things down

extension NightController {
    private func openLog(_ fileName: String) {
        do {
            log = try files.log(fileName)
        } catch {
            problem = "The recording can't be saved. \(describe(error))"
        }
    }

    private func note(_ event: NightEvent, _ detail: String = "") {
        append(LogEntry(time: .now, phone: phone, content: .event(event, detail: detail)))
    }

    private func append(_ entry: LogEntry) {
        do {
            try log?.append(entry)
        } catch {
            problem = "The recording can't be saved. \(describe(error))"
        }
    }

    private func save() {
        guard let record else { return }
        do {
            try files.saveRunning(record)
        } catch {
            problem = "The night can't be saved. \(describe(error))"
        }
    }
}

// MARK: - Before a night or a test starts

struct StartProblem: Identifiable {
    let text: String
    /// With this, it makes no sense to start.
    let isBlocking: Bool

    var id: String { text }
}

extension NightController {
    func problems(for plan: NightPlan, at now: Date) -> [StartProblem] {
        var problems = [StartProblem]()
        func add(_ text: String, isBlocking: Bool = false) {
            problems.append(StartProblem(text: text, isBlocking: isBlocking))
        }

        if plan.setsAlarm {
            if permissions.alarms != .authorized {
                add("SleepAlarm isn't allowed to set alarms.", isBlocking: true)
            }
            // A real night still has an alarm at the latest time, so that's better than nothing.
            let isNight = plan.kind == .sleep
            let consequence = isNight ? " Without it, the alarm rings at your latest time." : ""
            if !band.isReceiving(at: now) {
                add("No heart rate is arriving.\(consequence)", isBlocking: !isNight)
            } else if band.latest?.isOffWrist == true {
                add("The band isn't on your wrist.\(consequence)", isBlocking: !isNight)
            }
        }
        if plan.kind == .sleep, plan.latest.timeIntervalSince(now) > Tuning.longestUsualNight {
            add("Your latest time is \(duration(plan.latest.timeIntervalSince(now))) away. Is that right?")
        }
        if sound.volume < Tuning.quietVolume {
            let volume = sound.volume.formatted(.percent.precision(.fractionLength(0)))
            add("The media volume is only \(volume). The backup sound may be too quiet.")
        }
        if let output = sound.otherOutput {
            add("Sound plays on \(output), not on the iPhone's speaker.")
        }
        if permissions.notifications != .authorized {
            add("Notifications are off, so you can't stop the backup sound from the Lock Screen.")
        }
        if plan.kind.isWholeNight {
            if UIDevice.current.batteryState == .unplugged {
                add("The phone isn't charging.")
            }
            if ProcessInfo.processInfo.isLowPowerModeEnabled {
                add("Low Power Mode is on.")
            }
        }
        return problems
    }
}

// MARK: - Extra time

/// Asks iOS for up to about 30 more seconds in the background, for something that has to finish.
final class ExtraTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(_ reason: String) {
        // iOS closes the app if nobody ends this in time, so the handler keeps `self` alive until then.
        id = UIApplication.shared.beginBackgroundTask(withName: reason) {
            self.end()
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
