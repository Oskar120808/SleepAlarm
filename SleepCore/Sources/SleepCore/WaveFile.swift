import Foundation

/// Makes the app's sounds in memory, so it needs no audio files.
public enum WaveFile {
    private static let sampleRate = 44_100

    /// One second of silence, to play in a loop.
    public static let silence = file(samples: Array(repeating: 0, count: sampleRate))

    /// Four beeps and a pause, to play in a loop.
    ///
    /// Tests with smoke alarms found that a 520 Hz square wave wakes people better than a high tone.
    /// A square wave is also the loudest thing a small speaker can play.
    public static let beeps: Data = {
        let beepLength = 0.15
        let distance = 0.25
        var samples: [Int16] = []
        for index in 0..<Int(1.5 * Double(sampleRate)) {
            let time = Double(index) / Double(sampleRate)
            let beep = Int(time / distance)
            let timeInBeep = time - Double(beep) * distance
            guard beep < 4, timeInBeep < beepLength else {
                samples.append(0)
                continue
            }
            let isUp = (time * 520).truncatingRemainder(dividingBy: 1) < 0.5
            // A few milliseconds of fading at both ends, so the beeps don't click.
            let volume = min(1, timeInBeep / 0.005, (beepLength - timeInBeep) / 0.005)
            samples.append(Int16((isUp ? 1 : -1) * volume * Double(Int16.max)))
        }
        return file(samples: samples)
    }()

    /// A standard WAV file: one channel, 16 bits per sample.
    static func file(samples: [Int16]) -> Data {
        let bytesPerSample = 2
        let soundSize = samples.count * bytesPerSample

        var data = Data()
        data.append(contentsOf: "RIFF".utf8)
        data.append(littleEndian: UInt32(36 + soundSize))
        data.append(contentsOf: "WAVE".utf8)

        data.append(contentsOf: "fmt ".utf8)
        data.append(littleEndian: UInt32(16))
        data.append(littleEndian: UInt16(1)) // Uncompressed
        data.append(littleEndian: UInt16(1)) // One channel
        data.append(littleEndian: UInt32(sampleRate))
        data.append(littleEndian: UInt32(sampleRate * bytesPerSample))
        data.append(littleEndian: UInt16(bytesPerSample))
        data.append(littleEndian: UInt16(8 * bytesPerSample))

        data.append(contentsOf: "data".utf8)
        data.append(littleEndian: UInt32(soundSize))
        for sample in samples {
            data.append(littleEndian: sample)
        }
        return data
    }
}

extension Data {
    fileprivate mutating func append(littleEndian value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
