#if targetEnvironment(simulator)
import UIKit

/// The simulator has no Bluetooth. There, this sends made-up heart rates in the band's own format,
/// so the rest of the app can be tried. It isn't part of the app on the phone.
final class FakeBand {
    private var sending: Task<Void, Never>?

    func start(_ send: @escaping @MainActor (Data) -> Void) {
        sending?.cancel()
        sending = Task {
            var beat: UInt8 = 0
            while !Task.isCancelled {
                beat = (beat + 1) % 5
                send(Data([0x01, 58 + beat, 0x00]))
                // A real band wakes the app with every reading. This one can't, so in the background it
                // leaves gaps that are long enough for the silent audio to take over.
                let isInBackground = UIApplication.shared.applicationState == .background
                try? await Task.sleep(for: .seconds(isInBackground ? 8 : 1))
            }
        }
    }

    func stop() {
        sending?.cancel()
    }
}
#endif
