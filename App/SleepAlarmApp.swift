import SwiftUI

@main
struct SleepAlarmApp: App {
    @State private var alarmPermission = AlarmPermission()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(alarmPermission)
        }
    }
}
