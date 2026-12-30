import SleepCore
import SwiftUI

/// On screen while a test or a night is running.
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
                                .frame(maxWidth: .infinity, minHeight: 120)
                        }
                        .buttonStyle(.borderedProminent)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    } footer: {
                        if record.isBackupSounding {
                            Text("Nothing was ringing, so SleepAlarm is making the noise itself.")
                        }
                    }
                } else {
                    Section {
                        Label("Lock the phone now. Don't swipe SleepAlarm away in the app switcher, because then iOS won't start it again.", systemImage: "lock.iphone")
                    }
                }

                Section("What happens") {
                    ForEach(record.steps) { step in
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
                    Button("End this test", role: .destructive) { isAskingToEnd = true }
                        .confirmationDialog("End this test?", isPresented: $isAskingToEnd, titleVisibility: .visible) {
                            Button("End it and cancel the alarm", role: .destructive, action: night.endByHand)
                        }
                }
            }
            .navigationTitle(record.plan.kind.title)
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
            if replaceFailures.count < Tuning.replaceAttempts {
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
