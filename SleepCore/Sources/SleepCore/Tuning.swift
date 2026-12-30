import Foundation

/// Every number that can be tuned, in one place. Most of them are first guesses.
public enum Tuning {
    // MARK: The band

    /// Connected but without a reading for this long means that sharing is probably off.
    public static let sharingOffAfter: TimeInterval = 10
    /// During a night, a band that's connected but silent for this long is connected again.
    public static let reconnectAfter: TimeInterval = 60

    // MARK: Falling asleep

    /// The baseline is the median heart rate between these two moments after "Start night".
    /// Time without readings doesn't count, so after a dropout it takes that much longer.
    public static let baselineFrom: TimeInterval = 2 * 60
    public static let baselineUntil: TimeInterval = 10 * 60
    /// If tonight's baseline differs from the usual one by this much (0.08 is 8%), the usual one counts.
    public static let baselineTolerance = 0.08
    /// The usual baseline comes from the latest nights: at least this many, and at most.
    public static let fewestUsualNights = 3
    public static let mostUsualNights = 14
    /// Shorter nights don't count for that.
    public static let shortestUsualNight: TimeInterval = 3 * 60 * 60

    /// The heart rate at any moment is the median of this much time, half of it before and half after.
    public static let medianWindow: TimeInterval = 5 * 60
    /// Asleep: that median has been this far below the baseline for this long.
    public static let asleepDrop = 0.08
    public static let asleepFor: TimeInterval = 10 * 60
    /// A false start: soon after that, the median is back at the baseline for this long.
    /// It counts as back when it's no more than `awakeDrop` below.
    public static let awakeDrop = 0.03
    public static let awakeFor: TimeInterval = 5 * 60
    public static let falseStartWindow: TimeInterval = 30 * 60
    /// A gap in the readings doesn't interrupt those minutes unless it's longer than this.
    public static let longestIgnoredGap: TimeInterval = 15 * 60
    /// Nothing after this counts.
    public static let longestNight: TimeInterval = 24 * 60 * 60
    /// If the latest time is further away than this, the app asks whether that's right.
    public static let longestUsualNight: TimeInterval = 14 * 60 * 60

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
    /// If iOS refuses a new alarm, the app tries again after this long. After a few attempts it waits longer.
    public static let retryDelay: TimeInterval = 10
    public static let replaceAttempts = 3
    public static let longRetryDelay: TimeInterval = 5 * 60
    /// An alarm is never moved to a time that's closer than this.
    public static let shortestNotice: TimeInterval = 60

    // MARK: The backup sound

    /// If the alarm isn't ringing this long after it's due, the app makes the noise itself.
    public static let backupDelay: TimeInterval = 10
    /// If nobody has stopped the alarm after it has been ringing for this long, the app makes noise too.
    public static let joinInAfter: TimeInterval = 2 * 60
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
