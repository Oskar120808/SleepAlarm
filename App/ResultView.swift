import SleepCore
import SwiftUI

/// What a finished night or test showed.
struct ResultView: View {
    private let given: FinishedNight

    @Environment(NightController.self) private var night
    @State private var events: [LogEntry] = []
    @State private var recording: SleepDetector?
    @State private var wasCopied = false

    init(result: FinishedNight) {
        given = result
    }

    /// Up to date, also after the time from Google Health was entered.
    private var result: FinishedNight {
        night.results.first { $0.id == given.id } ?? given
    }

    var body: some View {
        let result = result
        let report = result.report
        List {
            if result.record.plan.kind.isWholeNight {
                SleepSections(result: result, recording: recording)
            }

            if result.record.plan.kind != .sleep {
                Section {
                    HStack {
                        VerdictIcon(verdict: report.verdict)
                            .font(.title)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading) {
                            Text(report.verdict.title).font(.headline)
                            Text(result.record.plan.start.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Checks") {
                ForEach(report.checks, id: \.title) { check in
                    Label {
                        VStack(alignment: .leading) {
                            Text(check.title)
                            Text(check.detail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        VerdictIcon(verdict: check.verdict)
                    }
                }
            }

            Section {
                Button(wasCopied ? "Copied" : "Copy the result", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = summary(report)
                    wasCopied = true
                }
                ShareLink(item: night.url(of: result)) {
                    Label("Share the recording", systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text("The recording has every heart rate in it. The copied result only has a few.")
            }

            Section("What happened") {
                ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                    Text(line(event))
                        .font(.footnote)
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle(result.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            events = night.events(of: result)
            if result.record.plan.kind.isWholeNight {
                recording = await night.detectSleep(in: result)
            }
        }
    }

    /// Text to paste into a chat.
    private func summary(_ report: NightReport) -> String {
        let checks = report.checks.map { "\($0.verdict.title): \($0.title). \($0.detail)" }
        return (["\(result.title): \(report.verdict.title)"] + sleepSummary + checks + [""] + events.map(line))
            .joined(separator: "\n")
    }

    private var sleepSummary: [String] {
        guard result.record.plan.kind.isWholeNight else { return [] }
        let found = (result.record.sleep ?? recording?.findings)?.start
        return [
            "Asleep according to SleepAlarm: \(found.map(clock) ?? "not found")",
            "Asleep according to Google Health: \(result.googleSleepStart.map(clock) ?? "not entered")",
        ]
    }

    private func line(_ entry: LogEntry) -> String {
        guard case .event(let event, let detail) = entry.content else { return "" }
        let name = event.rawValue.replacingOccurrences(of: "_", with: " ")
        return "\(clock(entry.time)) (\(entry.phone.rawValue)) \(name)\(detail.isEmpty ? "" : ": \(detail)")"
    }
}
