import AlarmKit
import SleepCore
import SwiftUI

/// Shows the night or test that's running, or everything else.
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
        .tint(.orange)
        // It's mostly used in a dark bedroom.
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: night.appOpened()
            case .background: night.appWentToBackground()
            default: break
            }
        }
    }
}

/// The settings for tonight, and what may be in the way.
struct HomeView: View {
    @Environment(NightController.self) private var night
    @AppStorage("sleepMinutes") private var sleepMinutes = 8 * 60
    @AppStorage("latestHour") private var hour = 4
    @AppStorage("latestMinute") private var minute = 30
    @State private var now = Date.now

    var body: some View {
        @Bindable var night = night
        let tonight = plan(startingAt: now)
        let problems = night.problems(for: tonight, at: now)

        NavigationStack {
            List {
                if let problem = night.problem {
                    Section {
                        Text(problem).foregroundStyle(.red)
                    }
                }

                ProblemSection(problems: problems)

                Section {
                    Stepper(value: $sleepMinutes, in: 60...12 * 60, step: 15) {
                        LabeledContent("Sleep length", value: duration(Double(sleepMinutes) * 60))
                    }
                    LatestTimePicker(hour: $hour, minute: $minute)
                } header: {
                    Text("Tonight")
                } footer: {
                    Text(explanation(of: tonight))
                }

                Section("Heart rate") {
                    HeartRateRow(size: 34)
                    ForEach(night.band.otherDevices, id: \.identifier) { device in
                        Button("This is my band: \(device.name ?? "No name")") {
                            night.band.use(device)
                        }
                    }
                }

                PermissionSection()

                if !nights.isEmpty {
                    Section("Nights") {
                        ForEach(nights) { result in
                            NavigationLink {
                                ResultView(result: result)
                            } label: {
                                NightRow(result: result)
                            }
                        }
                    }
                }

                Section {
                    NavigationLink("Tests") { TestsView() }
                    LabeledContent("Version", value: "\(AppInfo.version) (\(AppInfo.build))")
                }
            }
            .navigationTitle("SleepAlarm")
            .safeAreaInset(edge: .bottom) {
                StartButton(title: "Start night", isEnabled: !problems.contains(where: \.isBlocking)) {
                    plan(startingAt: .now)
                }
                .buttonStyle(.glassProminent)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
        }
        .task {
            // The heart rate, the volume, the charger and the time that's left can change at any moment.
            while !Task.isCancelled {
                now = .now
                try? await Task.sleep(for: .seconds(1))
            }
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
            .onAppear { night.wasSeen(result) }
        }
    }

    private var nights: [FinishedNight] {
        night.results.filter { $0.record.plan.kind == .sleep }
    }

    private func plan(startingAt start: Date) -> NightPlan {
        .sleep(
            start: start,
            latest: Calendar.current.next(hour: hour, minute: minute, after: start),
            length: Double(sleepMinutes) * 60
        )
    }

    private func explanation(of plan: NightPlan) -> String {
        let latest = plan.latest.formatted(date: .omitted, time: .shortened)
        let timeLeft = plan.latest.timeIntervalSince(plan.start)
        let length = plan.sleepLength ?? 0
        guard timeLeft > length else {
            return """
                \(latest) is only \(duration(timeLeft)) away, so that's when the alarm rings. \
                For \(duration(length)) of sleep, choose a later time.
                """
        }
        return """
            The alarm rings \(duration(length)) after you fall asleep, but never later than \(latest). \
            That's in \(duration(timeLeft)).
            """
    }
}

/// Starts a night or a test.
struct StartButton: View {
    let title: String
    let isEnabled: Bool
    let plan: () -> NightPlan

    @Environment(NightController.self) private var night

    var body: some View {
        Button {
            Task { await night.start(plan()) }
        } label: {
            Text(night.isStarting ? "Starting…" : title)
                .font(.title3.bold())
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .controlSize(.large)
        .disabled(night.isStarting || !isEnabled)
    }
}

/// What's wrong before a night or a test starts.
struct ProblemSection: View {
    let problems: [StartProblem]

    var body: some View {
        if !problems.isEmpty {
            Section("Check this first") {
                ForEach(problems) { problem in
                    Label {
                        Text(problem.text)
                    } icon: {
                        Image(systemName: problem.isBlocking ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(problem.isBlocking ? .red : .orange)
                    }
                }
            }
        }
    }
}

struct LatestTimePicker: View {
    @Binding var hour: Int
    @Binding var minute: Int

    var body: some View {
        DatePicker("Latest time", selection: time, displayedComponents: .hourAndMinute)
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            hour = parts.hour ?? hour
            minute = parts.minute ?? minute
        }
    }
}

private struct NightRow: View {
    let result: FinishedNight

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(result.record.plan.start.formatted(.dateTime.weekday(.wide).day().month()))
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(comparison)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if result.report.verdict != .passed {
                VerdictIcon(verdict: result.report.verdict)
            }
        }
    }

    private var summary: String {
        let alarm = result.record.due.formatted(date: .omitted, time: .shortened)
        guard let start = result.record.sleep?.start else { return "No sleep start found, alarm at \(alarm)" }
        return "Asleep at \(start.formatted(date: .omitted, time: .shortened)), alarm at \(alarm)"
    }

    private var comparison: String {
        guard result.googleSleepStart != nil else { return "Google Health's time is missing" }
        return result.comparison(with: result.record.sleep?.start) ?? "Google Health's time is saved"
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
    var size: CGFloat = 52

    @Environment(NightController.self) private var night

    var body: some View {
        // Redraws every second, so an old value never looks like a live one.
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let isReceiving = night.band.isReceiving(at: timeline.date)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(isReceiving ? "\(night.band.latest?.bpm ?? 0)" : "–")
                        .font(.system(size: size, weight: .semibold, design: .rounded))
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
