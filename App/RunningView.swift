import SleepCore
import SwiftUI

/// On screen while a night or a test is running.
struct RunningView: View {
    let record: NightRecord

    @Environment(NightController.self) private var night
    @State private var isAskingToEnd = false

    var body: some View {
        NavigationStack {
            List {
                if record.isRinging || record.isBackupSounding {
                    Section {
                        Button(action: night.stopRinging) {
                            Text("Stop")
                                .font(.largeTitle.bold())
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity, minHeight: 120)
                        }
                        .buttonStyle(.borderedProminent)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    } footer: {
                        if record.isBackupSounding {
                            Text(
                                record.backup?.reason == .ignored
                                    ? "Nobody stopped the alarm for 2 minutes, so SleepAlarm is making noise too."
                                    : "Nothing was ringing, so SleepAlarm is making the noise itself."
                            )
                        }
                    }
                } else {
                    Section {
                        Label("Lock the phone now. Don't swipe SleepAlarm away in the app switcher, because then iOS won't start it again.", systemImage: "lock.iphone")
                    }
                }

                if isNight {
                    AlarmSection(record: record)
                } else {
                    StepSection(steps: record.steps)
                }

                Section("Heart rate") {
                    HeartRateRow()
                    LabeledContent("Recorded", value: "\(night.stats.readings)")
                    LabeledContent("Longest gap", value: "\(Int(night.stats.longestGap.duration.rounded())) s")
                }

                if let problem = night.problem {
                    Section {
                        Text(problem).foregroundStyle(.red)
                    }
                }

                Section {
                    Button(isNight ? "End the night" : "End this test", role: .destructive) { isAskingToEnd = true }
                        .confirmationDialog(
                            isNight ? "End the night?" : "End this test?",
                            isPresented: $isAskingToEnd,
                            titleVisibility: .visible
                        ) {
                            Button("End it and cancel the alarm", role: .destructive, action: night.endByHand)
                        }
                }
            }
            .navigationTitle(isNight ? "Good night" : record.plan.kind.title)
        }
    }

    private var isNight: Bool { record.plan.kind == .sleep }
}

/// When the alarm rings tonight, and why then.
private struct AlarmSection: View {
    let record: NightRecord

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Alarm")
                    .foregroundStyle(.secondary)
                Text(record.due.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                Text(explanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var explanation: String {
        let length = duration(record.plan.sleepLength ?? 0)
        guard let start = record.sleep?.start else {
            return "That's your latest time. Once you're asleep, the alarm moves to \(length) later, if that's earlier than this."
        }
        let asleep = "You fell asleep at \(start.formatted(date: .omitted, time: .shortened))."
        let right = record.rightTime(at: .now)
        guard record.due == right else {
            return "\(asleep) \(length) later is \(right.formatted(date: .omitted, time: .shortened)), but the alarm isn't set for that yet."
        }
        return right < record.plan.latest
            ? "\(asleep) This is \(length) later."
            : "\(asleep) \(length) later would be after your latest time."
    }
}

/// What a test does, step by step.
private struct StepSection: View {
    let steps: [RunningStep]

    var body: some View {
        Section("What happens") {
            ForEach(steps) { step in
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: step.isDone ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(step.isDone ? .green : .secondary)
                        .accessibilityLabel(step.isDone ? "Done" : "Not yet")
                    Text(step.text)
                    Spacer()
                    Text(step.time.formatted(date: .omitted, time: .shortened))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct RunningStep: Identifiable {
    let text: String
    let time: Date
    let isDone: Bool

    var id: String { text }
}

extension NightRecord {
    /// What the app has done and will do, in order.
    var steps: [RunningStep] {
        var steps = [RunningStep]()
        func add(_ text: String, at time: Date, isDone: Bool) {
            steps.append(RunningStep(text: text, time: time, isDone: isDone))
        }

        let latest = plan.latest.formatted(date: .omitted, time: .shortened)
        add(plan.setsAlarm ? "Alarm set for \(latest)" : "No alarm set, on purpose", at: plan.start, isDone: true)

        if let closesAppAt = plan.closesAppAt {
            add("SleepAlarm closes itself", at: closesAppAt, isDone: closedItselfAt != nil)
        }
        var ringsAt = plan.latest
        if let replacement = plan.replacement {
            // If that keeps failing, the first alarm stays.
            if replaced != nil || replaceFailures.count < Tuning.replaceAttempts {
                ringsAt = replacement.newTime
            }
            let newTime = replacement.newTime.formatted(date: .omitted, time: .shortened)
            add("Replace it with one for \(newTime)", at: replacement.at, isDone: replaced != nil)
        }
        if plan.setsAlarm {
            add("The alarm rings", at: ringsAt, isDone: rangAt != nil)
        } else {
            add("The backup sound starts", at: ringsAt, isDone: backup != nil)
        }
        return steps
    }
}
