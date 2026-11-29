#if canImport(AudioKit) && canImport(SoundpipeAudioKit)
import AVFoundation
import AudioKit
import SoundpipeAudioKit

/// Pitch tracking with AudioKit's PitchTap, for comparing against the built-in detector.
/// This file only builds once the AudioKit and SoundpipeAudioKit packages are added to the app.
final class AudioKitPitchSource {
    private let engine = AudioEngine()
    private var tap: PitchTap?
    private var silence: Fader?

    /// Called on an audio thread with (frequency in Hz, amplitude 0...1).
    var onPitch: ((Float, Float) -> Void)?

    struct StartError: Error {}

    func start() throws {
        Settings.audioInputEnabled = true
        try? Settings.setSession(category: .playAndRecord, with: [.defaultToSpeaker, .allowBluetooth])

        guard let input = engine.input else { throw StartError() }
        let tap = PitchTap(input) { [weak self] pitch, amp in
            guard let pitch = pitch.first, let amp = amp.first else { return }
            self?.onPitch?(pitch, amp)
        }
        // The engine needs an output; feed it silence so the guitar isn't played back.
        let silence = Fader(input, gain: 0)
        engine.output = silence
        try engine.start()
        tap.start()
        self.tap = tap
        self.silence = silence
    }

    func stop() {
        tap?.stop()
        engine.stop()
        tap = nil
        silence = nil
    }
}
#endif
