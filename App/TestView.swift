import SleepCore
import SwiftUI

/// Explains a test and starts it.
struct TestView: View {
    let kind: NightPlan.Kind

    @Environment(NightController.self) private var night
    @AppStorage("latestHour") private var hour = 4
    @AppStorage("latestMinute") private var minute = 30
    @State private var now = Date.now

    var body: some View {
        let problems = night.problems(for: kind, at: now)
        List {
            Section {
                Text(kind.purpose)
            }

            Section("What to do") {
                ForEach(Array(kind.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(index + 1)")
                            .bold()
                            .foregroundStyle(.secondary)
                        Text(step)
                    }
                }
            }

            if kind == .night {
                Section {
                    LatestTimePicker(hour: $hour, minute: $minute)
                } footer: {
                    Text(nightExplanation)
                }
            }

            if kind != .night {
                Section {
                    Button("Hear it for 3 seconds", systemImage: "speaker.wave.3", action: night.playBackupSoundBriefly)
                } header: {
                    Text("Backup sound")
                } footer: {
                    Text("It uses the media volume. Change it with the volume buttons while it plays.")
                }
            }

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

            Section {
                Button {
                    Task { await night.start(plan) }
                } label: {
                    Text(night.isStarting ? "Starting…" : "Start")
                        .bold()
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(night.isStarting || problems.contains(where: \.isBlocking))
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                if let problem = night.problem {
                    Text(problem).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            night.prepareSoundCheck()
            // The heart rate, the volume and the charger can change at any time.
            while !Task.isCancelled {
                now = .now
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var plan: NightPlan {
        let start = Date.now
        switch kind {
        case .quick: return .quick(start: start)
        case .backup: return .backup(start: start)
        case .locked: return .locked(start: start)
        case .restart: return .restart(start: start)
        case .night, .sleep:
            return .night(start: start, latest: Calendar.current.next(hour: hour, minute: minute, after: start))
        }
    }

    private var nightExplanation: String {
        guard let replacement = plan.replacement else {
            return "That's less than half an hour away, so SleepAlarm won't replace the alarm in between."
        }
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        return """
            SleepAlarm sets an alarm for \(plan.latest.formatted(time)). At \(replacement.at.formatted(time)) it replaces it with one \
            for \(replacement.newTime.formatted(time)), so that's when it should ring.
            """
    }
}

private struct LatestTimePicker: View {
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
