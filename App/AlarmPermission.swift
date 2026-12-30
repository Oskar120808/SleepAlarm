import AlarmKit
import Observation

/// Whether iOS lets SleepAlarm set alarms, and the question that asks for it.
@Observable
final class AlarmPermission {
    private(set) var state = AlarmManager.shared.authorizationState
    private(set) var errorText: String?

    @ObservationIgnored private var isAsking = false

    /// Reads the current answer, and shows Apple's question if it hasn't been answered yet.
    /// Only call this while the app is open: iOS can't show the question in the background.
    func askIfNeeded() {
        state = AlarmManager.shared.authorizationState
        guard state == .notDetermined, !isAsking else { return }

        // The question itself makes the app briefly inactive, so this runs in its own task
        // instead of one that SwiftUI cancels when the scene changes.
        isAsking = true
        Task {
            do {
                state = try await AlarmManager.shared.requestAuthorization()
                errorText = nil
            } catch {
                state = AlarmManager.shared.authorizationState
                errorText = error.localizedDescription
            }
            isAsking = false
        }
    }
}
