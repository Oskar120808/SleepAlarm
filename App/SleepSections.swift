import Charts
import SleepCore
import SwiftUI

/// The part of a result that's about falling asleep: what SleepAlarm found, and what Google Health says.
struct SleepSections: View {
    let result: FinishedNight
    /// `nil` while the recording is still being read.
    let recording: SleepDetector?

    var body: some View {
        // The full night test didn't look for sleep while it was running, so its recording is searched now.
        let sleep = result.record.sleep ?? recording?.findings

        Section {
            VStack(alignment: .leading, spacing: 4) {
                if let start = sleep?.start {
                    Text("You fell asleep at")
                        .foregroundStyle(.secondary)
                    Text(start.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 52, weight: .semibold, design: .rounded))
                } else if sleep != nil || recording != nil {
                    Text("SleepAlarm couldn't tell when you fell asleep")
                        .font(.title3.bold())
                } else {
                    ProgressView()
                }
                ForEach(explanations(of: sleep), id: \.self) { text in
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }

        GoogleHealthSection(result: result, found: sleep?.start)

        Section {
            if let recording {
                HeartRateChart(
                    points: recording.curve,
                    baseline: sleep?.baseline,
                    found: sleep?.start,
                    google: result.googleSleepStart
                )
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        } header: {
            Text("Heart rate")
        } footer: {
            if let baseline = sleep?.baseline {
                Text(explanation(of: baseline))
            }
        }
    }

    private func explanations(of sleep: SleepFindings?) -> [String] {
        var texts = [String]()
        for wrong in sleep?.falseStarts ?? [] {
            texts.append("It looked like \(time(wrong)) at first, but then your heart rate went back up.")
        }
        if let start = sleep?.start {
            if let length = result.record.plan.sleepLength {
                let right = result.record.rightTime(at: result.record.plan.latest)
                texts.append(
                    start.addingTimeInterval(length) > result.record.plan.latest
                        ? "\(duration(length)) later would be after your latest time, so the alarm stayed at \(time(right))."
                        : "\(duration(length)) later is \(time(right)), so that's where the alarm belonged."
                )
            }
        } else if let baseline = sleep?.baseline {
            texts.append("Your heart rate never stayed at \(bpm(baseline.asleepBelow)) or less for 10 minutes.")
        } else if sleep != nil || recording != nil {
            texts.append("There wasn't enough heart rate to work it out.")
        }
        return texts
    }

    private func explanation(of baseline: Baseline) -> String {
        let threshold = "\(bpm(baseline.asleepBelow)) or less for 10 minutes counts as asleep."
        guard baseline.isUnusual, let usual = baseline.usual else {
            return "It was about \(bpm(baseline.tonight)) while you lay awake. \(threshold)"
        }
        return """
            It was about \(bpm(baseline.tonight)) in the first minutes. That's unusual for you, so SleepAlarm went by \
            your usual \(bpm(usual)). \(threshold)
            """
    }
}

/// Where you enter the time from Google Health.
private struct GoogleHealthSection: View {
    let result: FinishedNight
    let found: Date?

    @Environment(NightController.self) private var night
    /// What the picker shows until it's saved.
    @State private var entry: Date?

    var body: some View {
        Section {
            DatePicker("Fell asleep at", selection: selection, displayedComponents: .hourAndMinute)
            Button("Save") {
                night.setGoogleSleepStart(chosen, of: result)
                entry = nil
            }
            .disabled(chosen == result.googleSleepStart)
            if result.googleSleepStart != nil {
                Text(result.comparison(with: found) ?? "There's no time from SleepAlarm to compare it with.")
                    .bold()
            }
        } header: {
            Text("Google Health")
        } footer: {
            // Google counts the time it took you to fall asleep as part of the night:
            // https://support.google.com/googlehealth/answer/14236712
            Text(
                """
                In Google Health, tap Sleep duration on the Today tab and hold your finger on the graph. \
                If it begins with Awake, enter the time when that ends.
                """
            )
        }
    }

    private var selection: Binding<Date> {
        Binding {
            entry ?? result.googleSleepStart ?? found ?? result.record.plan.start
        } set: { time in
            entry = time
        }
    }

    /// The picker only cares about hours and minutes. You may have dozed off before you tapped Start night,
    /// but not hours before.
    private var chosen: Date {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: selection.wrappedValue)
        return Calendar.current.next(
            hour: parts.hour ?? 0,
            minute: parts.minute ?? 0,
            after: result.record.plan.start.addingTimeInterval(-4 * 60 * 60)
        )
    }
}

extension FinishedNight {
    /// How far SleepAlarm was off, if both times are known.
    func comparison(with found: Date?) -> String? {
        guard let google = googleSleepStart, let found else { return nil }
        // Without seconds, because that's how both are shown.
        func minute(_ date: Date) -> Int { Int((date.timeIntervalSinceReferenceDate / 60).rounded(.down)) }

        switch minute(found) - minute(google) {
        case 0: return "SleepAlarm found the same time"
        case let late where late > 0: return "SleepAlarm was \(late) min late"
        case let early: return "SleepAlarm was \(-early) min early"
        }
    }
}

/// The heart rate around the time you fell asleep. If that isn't known, the whole night.
private struct HeartRateChart: View {
    let points: [SleepDetector.Point]
    let baseline: Baseline?
    let found: Date?
    let google: Date?

    @State private var touched: Date?

    private static let heartRateColor = Color(red: 0.200, green: 0.549, blue: 0.929)
    private static let foundColor = Color(red: 0.906, green: 0.400, blue: 0.141)
    private static let googleColor = Color(red: 0, green: 0.659, blue: 0.533)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if found != nil || google != nil {
                HStack(spacing: 16) {
                    key("SleepAlarm", found, Self.foundColor)
                    key("Google Health", google, Self.googleColor)
                }
            }
            if visiblePoints.isEmpty {
                Text("There's no heart rate to show.")
                    .foregroundStyle(.secondary)
            } else {
                chart
            }
        }
        .padding(.vertical, 8)
    }

    private var chart: some View {
        Chart {
            if let baseline {
                RuleMark(y: .value("Asleep", baseline.asleepBelow))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .annotation(position: .bottom, alignment: .trailing) {
                        Text("Asleep: \(bpm(baseline.asleepBelow)) or less")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
            ForEach(visiblePoints) { point in
                LineMark(
                    x: .value("Time", point.time),
                    y: .value("Heart rate", point.bpm),
                    series: .value("Part", point.part)
                )
                .foregroundStyle(Self.heartRateColor)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let found {
                RuleMark(x: .value("SleepAlarm", found))
                    .foregroundStyle(Self.foundColor)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            if let google {
                RuleMark(x: .value("Google Health", google))
                    .foregroundStyle(Self.googleColor)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            if let point = touchedPoint {
                RuleMark(x: .value("Time", point.time))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        Text("\(time(point.time)): \(bpm(point.bpm)) bpm")
                            .font(.caption.bold())
                    }
            }
        }
        .chartXScale(domain: visibleTime)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXSelection(value: $touched)
        .frame(height: 220)
    }

    private func key(_ name: String, _ date: Date?, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Capsule()
                .fill(color)
                .frame(width: 3, height: 16)
            Text("\(name) \(date.map(time) ?? "–")")
                .font(.footnote)
        }
        .accessibilityElement(children: .combine)
    }

    /// From the start until an hour after falling asleep, but at least 2 hours.
    private var visibleTime: ClosedRange<Date> {
        let start = min(points.first?.time ?? .now, google ?? .distantFuture)
        let end = max(points.last?.time ?? .now, start.addingTimeInterval(60 * 60))
        guard let asleep = [found, google].compactMap({ $0 }).max() else { return start...end }
        let hour: TimeInterval = 60 * 60
        return start...min(end, max(start.addingTimeInterval(2 * hour), asleep.addingTimeInterval(hour)))
    }

    private var visiblePoints: [SleepDetector.Point] {
        let range = visibleTime
        return points.filter { range.contains($0.time) }
    }

    private var touchedPoint: SleepDetector.Point? {
        guard let touched else { return nil }
        return visiblePoints.min {
            abs($0.time.timeIntervalSince(touched)) < abs($1.time.timeIntervalSince(touched))
        }
    }
}

private nonisolated func time(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}
