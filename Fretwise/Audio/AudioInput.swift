import AVFoundation
import Accelerate

/// Listens to the microphone and publishes the pitch it hears.
/// Shared by the guitar tuner, the retune screen and the drum tuner.
final class AudioInput: ObservableObject {
    enum Mode { case strings, drums }

    /// Which pitch tracker listens. AudioKit needs its packages added to the project.
    enum Engine: String { case builtIn, audioKit }

    static var audioKitAvailable: Bool {
        #if canImport(AudioKit) && canImport(SoundpipeAudioKit)
        return true
        #else
        return false
        #endif
    }

    struct DrumHit: Equatable {
        let id: Int
        let frequency: Double
    }

    @Published private(set) var frequency: Double?
    @Published private(set) var level: Float = 0
    @Published private(set) var isRunning = false
    @Published private(set) var permissionDenied = false
    @Published private(set) var lastHit: DrumHit?
    @Published private(set) var usingAudioKit = false
    @Published var engineKind: Engine = Engine(rawValue: UserDefaults.standard.string(forKey: "pitchEngine") ?? "") ?? .builtIn {
        didSet {
            UserDefaults.standard.set(engineKind.rawValue, forKey: "pitchEngine")
            restartIfEngineChanged()
        }
    }
    @Published var mode: Mode = .strings {
        didSet {
            configure()
            restartIfEngineChanged()
        }
    }

    /// AudioKit is only used for strings, and only when it is installed.
    private var wantsAudioKit: Bool {
        engineKind == .audioKit && mode == .strings && AudioInput.audioKitAvailable
    }

    private func restartIfEngineChanged() {
        guard isRunning, usingAudioKit != wantsAudioKit else { return }
        stop()
        start()
    }

    #if canImport(AudioKit) && canImport(SoundpipeAudioKit)
    private var kit: AudioKitPitchSource?
    #endif

    private let engine = AVAudioEngine()
    private let analysisSize = 4096
    private let hopSize = 2048

    // Shared between the main thread and the audio thread (guarded by `lock`).
    private let lock = NSLock()
    private var detector = PitchDetector()
    private var currentMode: Mode = .strings
    private var pendingReset = false

    // Audio-thread only.
    private var samples: [Float] = []
    private var smoothedMidi: Double?
    private var previousLevel: Float = 0
    private var framesSinceHit = 100
    private var hitCountdown = 0
    private var hitReadings: [Double] = []
    private var hitCounter = 0

    // MARK: Start / stop

    func start() {
        guard !isRunning else { return }
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                if granted {
                    self.permissionDenied = false
                    if self.wantsAudioKit, self.startAudioKit() { return }
                    self.startEngine()
                } else {
                    self.permissionDenied = true
                }
            }
        }
    }

    func stop() {
        #if canImport(AudioKit) && canImport(SoundpipeAudioKit)
        if let kit {
            kit.stop()
            self.kit = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            usingAudioKit = false
            isRunning = false
            frequency = nil
            level = 0
            return
        }
        #endif
        guard engine.isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        isRunning = false
        frequency = nil
        level = 0
    }

    /// Returns false if AudioKit isn't installed or failed to start, so the built-in tracker can take over.
    private func startAudioKit() -> Bool {
        #if canImport(AudioKit) && canImport(SoundpipeAudioKit)
        let source = AudioKitPitchSource()
        source.onPitch = { [weak self] pitch, amp in
            DispatchQueue.main.async { self?.handleAudioKit(pitch: pitch, amp: amp) }
        }
        do {
            try source.start()
            kit = source
            usingAudioKit = true
            isRunning = true
            return true
        } catch {
            print("AudioKit error: \(error)")
            return false
        }
        #else
        return false
        #endif
    }

    private func handleAudioKit(pitch: Float, amp: Float) {
        level = amp
        if amp > 0.01, pitch > 30, pitch < 1500 {
            frequency = Double(pitch)
        } else if amp <= 0.01 {
            frequency = nil
        }
    }

    private func startEngine() {
        guard !engine.isRunning else { isRunning = true; return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [])
            try session.setActive(true)
        } catch {
            print("Audio session error: \(error)")
            return
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            print("No microphone available")
            return
        }
        let sampleRate = format.sampleRate
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(hopSize), format: format) { [weak self] buffer, _ in
            self?.process(buffer, sampleRate: sampleRate)
        }
        do {
            try engine.start()
            isRunning = true
        } catch {
            input.removeTap(onBus: 0)
            print("Audio engine error: \(error)")
        }
    }

    private func configure() {
        lock.lock()
        defer { lock.unlock() }
        switch mode {
        case .strings:
            detector = PitchDetector(threshold: 0.12, minFrequency: 30, maxFrequency: 1500)
        case .drums:
            // Drums are noisier, so accept less clean readings in a lower range.
            detector = PitchDetector(threshold: 0.25, minFrequency: 30, maxFrequency: 600)
        }
        currentMode = mode
        pendingReset = true
    }

    // MARK: Audio thread

    private func process(_ buffer: AVAudioPCMBuffer, sampleRate: Double) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: count))
        while samples.count >= analysisSize {
            let frame = Array(samples.prefix(analysisSize))
            samples.removeFirst(hopSize)
            analyse(frame, sampleRate: sampleRate)
        }
    }

    private func analyse(_ frame: [Float], sampleRate: Double) {
        lock.lock()
        let detector = self.detector
        let mode = self.currentMode
        if pendingReset {
            smoothedMidi = nil
            hitCountdown = 0
            pendingReset = false
        }
        lock.unlock()

        var rms: Float = 0
        vDSP_rmsqv(frame, 1, &rms, vDSP_Length(frame.count))
        let gate: Float = mode == .drums ? 0.02 : 0.008

        let reading = rms > gate ? detector.detect(frame, sampleRate: sampleRate) : nil

        // Smooth small wobbles, but jump straight to a new note.
        var shown: Double?
        if let reading, reading.confidence > 0.5 {
            let midi = NoteMath.midi(frequency: reading.frequency)
            if let previous = smoothedMidi, abs(previous - midi) < 0.5 {
                smoothedMidi = previous * 0.7 + midi * 0.3
            } else {
                smoothedMidi = midi
            }
            if let smoothed = smoothedMidi {
                shown = NoteMath.frequency(midi: smoothed)
            }
        } else if rms <= gate {
            smoothedMidi = nil
        }

        // Drum hits: a sudden jump in loudness, then the median pitch of the next few frames.
        var hit: DrumHit?
        if mode == .drums {
            framesSinceHit += 1
            if rms > gate * 2, rms > previousLevel * 2.5, framesSinceHit > 8 {
                framesSinceHit = 0
                hitReadings = []
                hitCountdown = 3
            }
            if hitCountdown > 0 {
                if let reading { hitReadings.append(reading.frequency) }
                hitCountdown -= 1
                if hitCountdown == 0, !hitReadings.isEmpty {
                    let sorted = hitReadings.sorted()
                    hitCounter += 1
                    hit = DrumHit(id: hitCounter, frequency: sorted[sorted.count / 2])
                }
            }
        }
        previousLevel = rms

        let silent = rms <= gate
        let newFrequency = shown
        let newHit = hit
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.level = rms
            if let newFrequency {
                self.frequency = newFrequency
            } else if silent {
                self.frequency = nil
            }
            if let newHit { self.lastHit = newHit }
        }
    }
}
