import AlarmKit
import SleepCore
import SwiftUI

/// Shows the test that's running, or everything else.
struct RootView: View {
    @Environment(NightController.self) private var night
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let record = night.record {
                RunningView(record: record)
            } else {
                HomeView()
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: night.appOpened()
            case .background: night.appWentToBackground()
            default: break
            }
        }
    }
}

struct HomeView: View {
    @Environment(NightController.self) private var night

    var body: some View {
        @Bindable var night = night
        NavigationStack {
            List {
                Section("Heart rate") {
                    HeartRateRow()
                    ForEach(night.band.otherDevices, id: \.identifier) { device in
                        Button("This is my band: \(device.name ?? "No name")") {
                            night.band.use(device)
                        }
                    }
                }

                PermissionSection()

                Section {
                    ForEach(NightPlan.Kind.allCases, id: \.self) { kind in
                        NavigationLink {
                            TestView(kind: kind)
                        } label: {
                            TestRow(kind: kind, verdict: lastVerdict(of: kind))
                        }
                    }
                } header: {
                    Text("Tests")
                } footer: {
                    Text("Do them in this order. Keep using your normal alarm.")
                }

                if !night.results.isEmpty {
                    Section("Results") {
                        ForEach(night.results) { result in
                            NavigationLink {
                                ResultView(result: result)
                            } label: {
                                ResultRow(result: result)
                            }
                        }
                    }
                }

                Section("This build") {
                    LabeledContent("Version", value: "\(AppInfo.version) (\(AppInfo.build))")
                    LabeledContent("iOS", value: AppInfo.iOSVersion)
                }
            }
            .navigationTitle("SleepAlarm")
        }
        .sheet(item: $night.newResult) { result in
            NavigationStack {
                ResultView(result: result)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { night.newResult = nil }
                        }
                    }
            }
        }
    }

    private func lastVerdict(of kind: NightPlan.Kind) -> NightReport.Verdict? {
        night.results.first { $0.record.plan.kind == kind }?.report.verdict
    }
}

/// Only there when something isn't allowed.
private struct PermissionSection: View {
    @Environment(NightController.self) private var night
    @Environment(\.openURL) private var openURL

    var body: some View {
        let permissions = night.permissions
        if permissions.alarms == .denied || permissions.notifications == .denied || night.band.status == .notAllowed {
            Section("Not allowed") {
                if permissions.alarms == .denied {
                    Label("Alarms. SleepAlarm can't work without them.", systemImage: "alarm")
                }
                if permissions.notifications == .denied {
                    Label("Notifications. The backup sound uses one for its Stop button.", systemImage: "bell")
                }
                if night.band.status == .notAllowed {
                    Label("Bluetooth. SleepAlarm needs it for the band.", systemImage: "heart")
                }
                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    openURL(url)
                }
            }
        }
        if let errorText = permissions.errorText {
            Section("Asking for alarms failed") {
                Text(errorText).foregroundStyle(.red)
            }
        }
    }
}

struct HeartRateRow: View {
    @Environment(NightController.self) private var night

    var body: some View {
        // Redraws every second, so an old value never looks like a live one.
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let isReceiving = night.band.isReceiving(at: timeline.date)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(isReceiving ? "\(night.band.latest?.bpm ?? 0)" : "–")
                        .font(.system(size: 52, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("bpm")
                        .foregroundStyle(.secondary)
                }
                Text(explanation(at: timeline.date))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let problem = night.band.problem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func explanation(at now: Date) -> String {
        let band = night.band
        switch band.status {
        case .off:
            return "Not connected."
        case .bluetoothOff:
            return "Bluetooth is off. Turn it on."
        case .notAllowed:
            return "SleepAlarm isn't allowed to use Bluetooth."
        case .searching:
            return "Looking for the band. In Google Health, open Connections and your band. Turn on Share heart rate and Always visible."
        case .connecting:
            return "Waiting for the band. Is it close by and charged?"
        case .waiting:
            return "Connected. Waiting for the first heart rate."
        case .silent:
            return "The band is connected but sends no heart rate. In Google Health, open Connections and your band. Turn on Share heart rate."
        case .live:
            guard let latest = band.latest, band.isReceiving(at: now) else {
                let seconds = Int(now.timeIntervalSince(band.latest?.time ?? now))
                return "No heart rate for \(seconds) seconds."
            }
            return latest.isOffWrist ? "The band isn't on your wrist." : "Live from \(band.bandName ?? "the band")"
        }
    }
}

private struct TestRow: View {
    let kind: NightPlan.Kind
    let verdict: NightReport.Verdict?

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(kind.title)
                Text(kind.duration)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let verdict {
                VerdictIcon(verdict: verdict)
            }
        }
    }
}

private struct ResultRow: View {
    let result: FinishedNight

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(result.record.plan.kind.title)
                Text(result.record.plan.start.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VerdictIcon(verdict: result.report.verdict)
        }
    }
}

struct VerdictIcon: View {
    let verdict: NightReport.Verdict

    var body: some View {
        switch verdict {
        case .passed: icon("checkmark.circle.fill", .green)
        case .failed: icon("xmark.circle.fill", .red)
        case .unclear: icon("questionmark.circle.fill", .orange)
        }
    }

    private func icon(_ name: String, _ color: Color) -> some View {
        Image(systemName: name)
            .foregroundStyle(color)
            .accessibilityLabel(verdict.title)
    }
}
