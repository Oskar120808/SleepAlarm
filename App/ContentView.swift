import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(AlarmPermission.self) private var alarmPermission
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label(
                        "This test version can't set alarms yet. Keep using your normal alarm.",
                        systemImage: "exclamationmark.triangle"
                    )
                }

                Section("Alarms") {
                    LabeledContent("Permission", value: permissionText)

                    if let errorText = alarmPermission.errorText {
                        Text(errorText)
                            .foregroundStyle(.red)
                    }

                    switch alarmPermission.state {
                    case .denied:
                        Button("Open Settings", action: openSettings)
                    case .notDetermined:
                        Button("Ask for permission", action: alarmPermission.askIfNeeded)
                    default:
                        EmptyView()
                    }
                }

                Section("This build") {
                    LabeledContent("Version", value: AppInfo.version)
                    LabeledContent("Build", value: AppInfo.build)
                    LabeledContent("iOS", value: AppInfo.iOSVersion)
                }
            }
            .navigationTitle("SleepAlarm")
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                alarmPermission.askIfNeeded()
            }
        }
    }

    private var permissionText: String {
        switch alarmPermission.state {
        case .authorized: "Allowed"
        case .denied: "Not allowed"
        case .notDetermined: "Not answered yet"
        @unknown default: "Unknown"
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}
