import AVFoundation
import SleepCore

/// Plays the backup sound, and the silence that keeps the app awake when the band doesn't.
final class SoundPlayer {
    enum Track {
        case silence
        case backup
    }

    enum Failure: LocalizedError {
        case refused

        var errorDescription: String? { "iOS refused to play the sound." }
    }

    /// What should be playing now.
    private(set) var track: Track?
    private var player: AVAudioPlayer?
    private let session = AVAudioSession.sharedInstance()

    /// Does nothing if this is already playing, so it's safe to call every second.
    func play(_ track: Track) throws {
        if self.track == track, player?.isPlaying == true { return }

        try activate()
        let player = try AVAudioPlayer(
            data: track == .silence ? WaveFile.silence : WaveFile.beeps,
            fileTypeHint: AVFileType.wav.rawValue
        )
        player.numberOfLoops = -1
        guard player.play() else { throw Failure.refused }

        self.player?.stop()
        self.player = player
        self.track = track
    }

    func stop() {
        guard track != nil else { return }
        player?.stop()
        player = nil
        track = nil
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// The volume and the output are only up to date after this.
    func prepare() {
        try? activate()
    }

    /// The media volume from 0 to 1. Silent mode doesn't change it, and apps can't.
    var volume: Float { session.outputVolume }

    /// Where sound goes if it isn't the iPhone's own speaker, for example headphones.
    var otherOutput: String? {
        guard let output = session.currentRoute.outputs.first, output.portType != .builtInSpeaker else { return nil }
        return output.portName
    }

    /// For the recording.
    var summary: String {
        "volume \(Int((volume * 100).rounded()))%, output \(otherOutput ?? "speaker")"
    }

    /// `.playback` ignores silent mode. Without `.mixWithOthers`, iOS wouldn't let it start in the background.
    private func activate() throws {
        try session.setCategory(.playback, mode: .default, options: .mixWithOthers)
        try session.setActive(true)
    }
}
