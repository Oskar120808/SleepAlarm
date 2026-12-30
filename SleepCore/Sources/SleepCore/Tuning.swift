import Foundation

/// Every number that can be tuned, in one place. Most of them are first guesses.
public enum Tuning {
    // MARK: The band

    /// Connected but without a reading for this long means that sharing is probably off.
    public static let sharingOffAfter: TimeInterval = 10
    /// During a night, a band that's connected but silent for this long is connected again.
    public static let reconnectAfter: TimeInterval = 60

    // MARK: Staying awake

    /// Without a reading for this long, the app plays silent audio so iOS doesn't pause it.
    /// iOS lets an app run for about 10 seconds after a Bluetooth event, so stay well below that.
    public static let silentAudioAfter: TimeInterval = 5
    /// How long readings must have been back before the silent audio stops.
    public static let silentAudioUntilSteadyFor: TimeInterval = 60

    // MARK: Alarms

    /// How often to check that the alarm is still set.
    public static let alarmCheckInterval: TimeInterval = 60
    /// From this long before the alarm is due, the app checks about every second.
    public static let alarmWatchedClosely: TimeInterval = 5
    /// If iOS takes longer than this to say what the alarm is doing, the app stops waiting for it.
    public static let alarmAnswerLimit: TimeInterval = 3
    /// How often to try replacing an alarm, and how long to wait in between.
    public static let replaceAttempts = 3
    public static let retryDelay: TimeInterval = 10

    // MARK: The backup sound

    /// If the alarm isn't ringing this long after it's due, the app makes the noise itself.
    public static let backupDelay: TimeInterval = 10
    /// Later than this, a backup sound no longer makes sense.
    public static let backupWindow: TimeInterval = 60 * 60
    /// The backup sound stops by itself after this long.
    public static let backupMaximum: TimeInterval = 15 * 60
    /// Below this media volume (0 to 1) the app warns that the backup sound may be too quiet.
    public static let quietVolume: Float = 0.6

    // MARK: Judging a test

    /// A longer gap between two readings counts as a recording problem.
    public static let longestGoodGap: TimeInterval = 30
    /// The same for a whole night, which has to cope with a dropout of 10 minutes.
    public static let longestGoodGapAtNight: TimeInterval = 10 * 60
    /// An alarm that rings later than this counts as late.
    public static let longestGoodDelay: TimeInterval = 10
    /// The backup sound should start within this time after `backupDelay`.
    public static let longestGoodBackupDelay: TimeInterval = 5
}
