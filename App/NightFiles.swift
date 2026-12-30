import Foundation
import SleepCore

/// A test or night that's over.
///
/// Anything that's added here or in `NightRecord` has to be optional. Otherwise nights saved by older versions
/// can't be read any more.
nonisolated struct FinishedNight: Codable, Identifiable {
    let record: NightRecord
    let stats: RecordingStats
    /// When you fell asleep according to Google Health. Entered by hand.
    var googleSleepStart: Date?

    var id: String { record.fileName }
    var report: NightReport { NightReport(record: record, stats: stats, clock: clock) }
}

extension FinishedNight {
    /// A night is known by the evening it began, and a test by its name.
    var title: String {
        record.plan.kind == .sleep
            ? record.plan.start.formatted(.dateTime.weekday(.wide).day().month())
            : record.plan.kind.title
    }
}

/// The files on the phone. Recordings go to SleepAlarm's folder in the Files app, everything else stays out of sight.
struct NightFiles {
    private let recordings = URL.documentsDirectory
    private let results = URL.applicationSupportDirectory.appending(path: "Results", directoryHint: .isDirectory)
    private let running = URL.applicationSupportDirectory.appending(path: "running.json")

    /// The files have to stay usable while the phone is locked. That's possible from the first unlock after a restart.
    fileprivate static let writing: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]

    // MARK: The night that's running

    var hasRunningNight: Bool {
        FileManager.default.fileExists(atPath: running.path)
    }

    func runningNight() -> NightRecord? {
        guard let data = try? Data(contentsOf: running) else { return nil }
        return try? JSONDecoder().decode(NightRecord.self, from: data)
    }

    func saveRunning(_ record: NightRecord) throws {
        try FileManager.default.createDirectory(at: results, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: running, options: Self.writing)
    }

    // MARK: Finished nights

    func finishedNights() -> [FinishedNight] {
        let files = (try? FileManager.default.contentsOfDirectory(at: results, includingPropertiesForKeys: nil)) ?? []
        return files
            .compactMap { try? JSONDecoder().decode(FinishedNight.self, from: Data(contentsOf: $0)) }
            .sorted { $0.record.plan.start > $1.record.plan.start }
    }

    func finish(_ night: FinishedNight) throws {
        // Remove the running night in any case. Otherwise the app would carry on with it at the next start.
        defer { try? FileManager.default.removeItem(at: running) }
        try save(night)
    }

    func save(_ night: FinishedNight) throws {
        let file = results.appending(path: night.id).appendingPathExtension("json")
        try JSONEncoder().encode(night).write(to: file, options: Self.writing)
    }

    // MARK: Recordings

    func newFileName(for plan: NightPlan) -> String {
        let time = plan.start.formatted(
            Date.VerbatimFormatStyle(
                format: """
                    \(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \
                    \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)
                    """,
                timeZone: .current,
                calendar: Calendar(identifier: .gregorian)
            )
        )
        return "\(time) \(plan.kind.rawValue).csv"
    }

    func url(of fileName: String) -> URL {
        recordings.appending(path: fileName)
    }

    func log(_ fileName: String) throws -> NightLog {
        try NightLog(url: url(of: fileName))
    }

    func readings(of fileName: String) -> [HeartRateReading] {
        LogEntry.entries(inCSV: text(of: fileName)).compactMap(\.reading)
    }

    func events(of fileName: String) -> [LogEntry] {
        // A night has about 30,000 heart rates and a handful of events, so leave out the heart rates before reading the rest.
        text(of: fileName)
            .split(whereSeparator: \.isNewline)
            .filter { !$0.contains(",heart_rate,") }
            .compactMap { LogEntry(csvLine: String($0)) }
    }

    private func text(of fileName: String) -> String {
        (try? String(contentsOf: url(of: fileName), encoding: .utf8)) ?? ""
    }

    /// Looks for the sleep start in a finished recording. A whole night takes a moment to read, so this
    /// doesn't happen on the main thread.
    @concurrent
    nonisolated static func detectSleep(in recording: URL, from start: Date, to end: Date) async -> SleepDetector {
        let text = (try? String(contentsOf: recording, encoding: .utf8)) ?? ""
        var detector = SleepDetector(start: start, readings: LogEntry.entries(inCSV: text).compactMap(\.reading))
        detector.update(at: end)
        return detector
    }
}

/// Adds lines to a recording. Every line is written right away, so nothing is lost when iOS closes the app.
final class NightLog {
    private let file: FileHandle

    init(url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) {
            try Data("\(LogEntry.csvHeader)\n".utf8).write(to: url, options: NightFiles.writing)
        }
        file = try FileHandle(forWritingTo: url)
        try file.seekToEnd()
    }

    func append(_ entry: LogEntry) throws {
        try file.write(contentsOf: Data("\(entry.csvLine)\n".utf8))
    }
}
