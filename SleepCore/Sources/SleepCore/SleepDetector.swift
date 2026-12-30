import Foundation

/// The heart rate while lying awake. Falling asleep shows up as a drop below it.
public struct Baseline: Codable, Equatable, Sendable {
    /// The median of the first minutes of this night.
    public let tonight: Double
    /// The same from earlier nights, once there are enough of them.
    public let usual: Double?

    public init(tonight: Double, usual: Double? = nil) {
        self.tonight = tonight
        self.usual = usual
    }

    /// Far below the usual one probably means that you were already asleep during those minutes,
    /// and far above it that you weren't lying still yet.
    public var isUnusual: Bool {
        guard let usual else { return false }
        return abs(tonight - usual) >= usual * Tuning.baselineTolerance
    }

    /// The one that counts tonight.
    public var bpm: Double {
        guard let usual, isUnusual else { return tonight }
        return usual
    }

    /// At or below this, you're probably asleep.
    public var asleepBelow: Double { bpm * (1 - Tuning.asleepDrop) }
    /// At or above this, you're probably awake.
    public var awakeAbove: Double { bpm * (1 - Tuning.awakeDrop) }

    /// Short nights don't count, because a nap or a test during the day says little about lying in bed.
    ///
    /// - Parameter nights: Earlier nights, the latest one first.
    public static func usual(in nights: [NightRecord]) -> Double? {
        let recent = nights
            .filter { ($0.length ?? 0) >= Tuning.shortestUsualNight }
            .compactMap { $0.sleep?.baseline?.tonight }
            .prefix(Tuning.mostUsualNights)
        return recent.count >= Tuning.fewestUsualNights ? recent.median : nil
    }
}

/// What the heart rate has said so far about falling asleep.
public struct SleepFindings: Codable, Equatable, Sendable {
    public internal(set) var baseline: Baseline?
    /// When you fell asleep.
    public internal(set) var start: Date?
    /// Moments that looked like falling asleep, until the heart rate went back up.
    public internal(set) var falseStarts: [Date] = []

    public init() {}
}

/// Works out from the heart rate when somebody fell asleep.
///
/// The same readings always lead to the same findings, so nothing in here has to be saved.
/// After a restart, the app feeds in the recording again.
public struct SleepDetector: Sendable {
    public private(set) var findings = SleepFindings()

    private let start: Date
    private let usualBaseline: Double?
    /// The heart rates, cut into pieces of 10 seconds. A piece without readings is empty.
    private var pieces: [[Double]] = []
    /// The next piece to judge. The first minutes are for lying down.
    private var next = pieceCount(in: Tuning.baselineFrom)
    private var stretch = Stretch()
    /// The piece at which it was clear that somebody is asleep.
    private var foundAt = 0

    public init(start: Date, usualBaseline: Double? = nil, readings: [HeartRateReading] = []) {
        self.start = start
        self.usualBaseline = usualBaseline
        for reading in readings {
            add(reading)
        }
    }

    public mutating func add(_ reading: HeartRateReading) {
        let seconds = reading.time.timeIntervalSince(start)
        guard !reading.isOffWrist, seconds >= 0, seconds < Tuning.longestNight else { return }

        let index = pieceCount(in: seconds)
        while pieces.count <= index {
            pieces.append([])
        }
        pieces[index].append(Double(reading.bpm))
    }

    /// Call this about once a second. All readings up to `now` have to be in already.
    public mutating func update(at now: Date) {
        let complete = pieceCount(in: min(max(0, now.timeIntervalSince(start)), Tuning.longestNight))
        if findings.baseline == nil {
            findings.baseline = firstMinutes(completePieces: complete)
        }
        guard let baseline = findings.baseline else { return }

        // The median around a moment also needs the readings after it, so this runs 2.5 minutes behind.
        while next + halfWindow <= complete, !isSettled {
            if let bpm = median(around: next) {
                judge(bpm, at: next, against: baseline)
            }
            next += 1
        }
    }

    /// Waking up after half an hour or more changes nothing.
    private var isSettled: Bool {
        findings.start != nil && next - foundAt > pieceCount(in: Tuning.falseStartWindow)
    }

    private mutating func judge(_ bpm: Double, at index: Int, against baseline: Baseline) {
        if let start = findings.start {
            stretch.add(index, if: bpm >= baseline.awakeAbove)
            guard stretch.count >= pieceCount(in: Tuning.awakeFor) else { return }
            findings.falseStarts.append(start)
            findings.start = nil
        } else {
            stretch.add(index, if: bpm <= baseline.asleepBelow)
            guard stretch.count >= pieceCount(in: Tuning.asleepFor) else { return }
            findings.start = time(of: stretch.first)
            foundAt = index
        }
        stretch = Stretch()
    }

    /// `nil` until there are enough of them.
    private func firstMinutes(completePieces: Int) -> Baseline? {
        let needed = pieceCount(in: Tuning.baselineUntil - Tuning.baselineFrom)
        let filled = pieces
            .prefix(completePieces)
            .dropFirst(pieceCount(in: Tuning.baselineFrom))
            .filter { !$0.isEmpty }
            .prefix(needed)
        guard filled.count == needed, let median = filled.flatMap({ $0 }).median else { return nil }
        return Baseline(tonight: median, usual: usualBaseline)
    }

    /// `nil` if more than half of the 5 minutes are missing.
    private func median(around index: Int) -> Double? {
        let window = pieces.prefix(index + halfWindow).dropFirst(max(0, index - halfWindow))
        guard window.count(where: { !$0.isEmpty }) >= halfWindow else { return nil }
        return window.flatMap { $0 }.median
    }

    private func time(of index: Int) -> Date {
        start.addingTimeInterval(Double(index) * pieceLength)
    }
}

// MARK: - For a chart

extension SleepDetector {
    public struct Point: Identifiable, Equatable, Sendable {
        public let time: Date
        public let bpm: Double
        /// Goes up after every gap, so a chart doesn't draw a line across it.
        public let part: Int

        public var id: Date { time }
    }

    /// The median heart rate, once a minute. There are no points where readings are missing.
    public var curve: [Point] {
        var points = [Point]()
        var part = 0
        for index in stride(from: 0, to: pieces.count, by: pieceCount(in: 60)) {
            if let bpm = median(around: index) {
                points.append(Point(time: time(of: index), bpm: bpm, part: part))
            } else {
                part += 1
            }
        }
        return points
    }
}

// MARK: - Helpers

private let pieceLength: TimeInterval = 10
private let halfWindow = pieceCount(in: Tuning.medianWindow / 2)

/// How many whole pieces fit into this time.
private func pieceCount(in duration: TimeInterval) -> Int {
    Int(duration / pieceLength)
}

/// Neighbouring pieces that all say the same. Missing ones are skipped, unless there are too many in a row.
private struct Stretch {
    private(set) var first = 0
    private(set) var count = 0
    private var last = 0

    mutating func add(_ index: Int, if saysSo: Bool) {
        guard saysSo else {
            count = 0
            return
        }
        if count == 0 || index - last > pieceCount(in: Tuning.longestIgnoredGap) {
            first = index
            count = 0
        }
        last = index
        count += 1
    }
}

extension Sequence<Double> {
    var median: Double? {
        let values = sorted()
        guard !values.isEmpty else { return nil }
        let middle = values.count / 2
        return values.count.isMultiple(of: 2) ? (values[middle - 1] + values[middle]) / 2 : values[middle]
    }
}
