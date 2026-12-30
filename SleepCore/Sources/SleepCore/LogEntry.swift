import Foundation

/// What the phone was doing when something happened.
public enum PhoneState: String, Codable, Sendable {
    /// SleepAlarm was on the screen.
    case open
    /// SleepAlarm was in the background, and the phone was unlocked or has no passcode.
    case background
    /// The phone was locked.
    case locked
}

/// A time, and what the phone was doing then.
public struct Moment: Codable, Equatable, Sendable {
    public let time: Date
    public let phone: PhoneState

    public init(time: Date, phone: PhoneState) {
        self.time = time
        self.phone = phone
    }
}

/// What can happen during a night. These names end up in the CSV files, so don't rename them.
public enum NightEvent: String, CaseIterable, Sendable {
    case started
    case ended
    case appLaunched = "app_launched"
    case appClosing = "app_closing"
    case bluetooth
    case bandConnected = "band_connected"
    case bandSending = "band_sending"
    case bandDisconnected = "band_disconnected"
    case bandProblem = "band_problem"
    case silentAudioOn = "silent_audio_on"
    case silentAudioOff = "silent_audio_off"
    case alarmSet = "alarm_set"
    case alarmReplaced = "alarm_replaced"
    case alarmProblem = "alarm_problem"
    case alarmRinging = "alarm_ringing"
    case alarmStopped = "alarm_stopped"
    /// The heart rate while awake is known.
    case baseline
    case fellAsleep = "fell_asleep"
    /// It only looked like falling asleep.
    case falseStart = "false_start"
    /// Entered by hand: when you fell asleep according to Google Health.
    case googleSleepStart = "google_sleep_start"
    case backupStarted = "backup_started"
    case backupStopped = "backup_stopped"
    case soundProblem = "sound_problem"
}

/// One line of a night's CSV file: a heart rate or an event.
public struct LogEntry: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case heartRate(Int)
        case event(NightEvent, detail: String)
    }

    public let time: Date
    public let phone: PhoneState
    public let content: Content

    public init(time: Date, phone: PhoneState, content: Content) {
        self.time = time
        self.phone = phone
        self.content = content
    }

    public var reading: HeartRateReading? {
        guard case .heartRate(let bpm) = content else { return nil }
        return HeartRateReading(time: time, bpm: bpm)
    }
}

// MARK: - CSV

extension LogEntry {
    public static let csvHeader = "time,type,bpm,phone,detail"

    private static let heartRateType = "heart_rate"

    /// Local time with its offset from UTC, so a clock change during the night can't cause confusion.
    private static let timeStyle = Date.ISO8601FormatStyle(
        timeZoneSeparator: .colon,
        includingFractionalSeconds: true,
        timeZone: .autoupdatingCurrent
    )

    public var csvLine: String {
        let time = time.formatted(Self.timeStyle)
        switch content {
        case .heartRate(let bpm):
            return "\(time),\(Self.heartRateType),\(bpm),\(phone.rawValue),"
        case .event(let event, let detail):
            return "\(time),\(event.rawValue),,\(phone.rawValue),\(Self.quoted(detail))"
        }
    }

    public init?(csvLine: String) {
        // Only the last column can contain commas.
        let columns = csvLine
            .split(separator: ",", maxSplits: 4, omittingEmptySubsequences: false)
            .map(String.init)
        guard
            columns.count == 5,
            let time = try? Date(columns[0], strategy: Self.timeStyle),
            let phone = PhoneState(rawValue: columns[3])
        else { return nil }

        if columns[1] == Self.heartRateType {
            guard let bpm = Int(columns[2]) else { return nil }
            self.init(time: time, phone: phone, content: .heartRate(bpm))
        } else {
            guard let event = NightEvent(rawValue: columns[1]) else { return nil }
            self.init(time: time, phone: phone, content: .event(event, detail: Self.unquoted(columns[4])))
        }
    }

    /// Reads a whole file and skips lines it doesn't understand, such as one that was cut off.
    public static func entries(inCSV text: String) -> [LogEntry] {
        text.split(whereSeparator: \.isNewline).compactMap { LogEntry(csvLine: String($0)) }
    }

    private static func quoted(_ text: String) -> String {
        let oneLine = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard oneLine.contains(where: { $0 == "," || $0 == "\"" }) else { return oneLine }
        return "\"" + oneLine.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func unquoted(_ text: String) -> String {
        guard text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") else { return text }
        return text.dropFirst().dropLast().replacingOccurrences(of: "\"\"", with: "\"")
    }
}
