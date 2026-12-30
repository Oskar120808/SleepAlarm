import SleepCore
import SwiftUI

/// Tests for the parts that only the phone can prove: alarms, sound and Bluetooth while it's locked.
struct TestsView: View {
    @Environment(NightController.self) private var night

    var body: some View {
        List {
            Section {
                ForEach(NightPlan.Kind.tests, id: \.self) { kind in
                    NavigationLink {
                        TestView(kind: kind)
                    } label: {
                        TestRow(kind: kind, verdict: lastVerdict(of: kind))
                    }
                }
            } footer: {
                Text("Do them in this order. Keep using your normal alarm.")
            }

            if !results.isEmpty {
                Section("Results") {
                    ForEach(results) { result in
                        NavigationLink {
                            ResultView(result: result)
                        } label: {
                            ResultRow(result: result)
                        }
                    }
                }
            }
        }
        .navigationTitle("Tests")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var results: [FinishedNight] {
        night.results.filter { $0.record.plan.kind != .sleep }
    }

    private func lastVerdict(of kind: NightPlan.Kind) -> NightReport.Verdict? {
        results.first { $0.record.plan.kind == kind }?.report.verdict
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
