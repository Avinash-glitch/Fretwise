import AVFoundation
import Speech

/// Say the notes of a tuning ("E B E F sharp B E") and get them back as text.
final class VoiceNotes: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var heard = ""
    @Published private(set) var problem: String?

    /// Called with the notes understood so far, while you speak.
    var onNotes: (([String]) -> Void)?
    /// Called once when listening ends.
    var onFinish: (() -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func start() {
        problem = nil
        heard = ""
        // Without this entry in the app's Info settings iOS would stop the app, so check first.
        guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else {
            problem = "Voice needs one setting in Xcode: Info › Privacy - Speech Recognition Usage Description."
            return
        }
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                guard status == .authorized else {
                    self.problem = "Speech recognition is off for Fretwise. Turn it on in Settings."
                    return
                }
                AVAudioApplication.requestRecordPermission { granted in
                    DispatchQueue.main.async {
                        if granted { self.begin() } else { self.problem = "Microphone access is off." }
                    }
                }
            }
        }
    }

    func stop() {
        guard isListening else { return }
        finish()
    }

    private func begin() {
        guard !isListening, let recognizer, recognizer.isAvailable else {
            problem = "Speech recognition isn't available right now."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [])
            try session.setActive(true)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.taskHint = .dictation
            request.contextualStrings = ["E", "B", "A", "D", "G", "F sharp", "C sharp", "B flat", "E flat", "sharp", "flat"]
            self.request = request

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self, self.isListening else { return }
                    if let result {
                        self.heard = result.bestTranscription.formattedString
                        self.onNotes?(VoiceNotes.notes(from: self.heard))
                        if result.isFinal { self.finish() }
                    }
                    if error != nil { self.finish() }
                }
            }
            isListening = true
        } catch {
            problem = "Couldn't start listening."
            cleanUp()
        }
    }

    private func finish() {
        cleanUp()
        onFinish?()
    }

    private func cleanUp() {
        isListening = false
        if engine.isRunning {
            engine.stop()
        }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
    }

    // MARK: Turning words into notes

    /// Words that speech recognition often returns when you say a letter.
    private static let spokenLetters: [String: String] = [
        "bee": "B", "dee": "D", "gee": "G", "see": "C", "sea": "C",
        "ef": "F", "eff": "F", "ay": "A", "ee": "E"
    ]

    /// "E B E F sharp B E" or "EBE F# BE" → ["E", "B", "E", "F#", "B", "E"].
    static func notes(from text: String) -> [String] {
        var notes: [String] = []
        let cleaned = text.lowercased()
            .replacingOccurrences(of: "♯", with: "#")
            .replacingOccurrences(of: "♭", with: " flat ")
            .replacingOccurrences(of: "#", with: " sharp ")
        let words = cleaned.split(whereSeparator: { !$0.isLetter }).map(String.init)
        for word in words {
            if word == "sharp" {
                if let last = notes.popLast() { notes.append(last + "♯") }
            } else if word == "flat" {
                if let last = notes.popLast() { notes.append(last + "♭") }
            } else if let letter = spokenLetters[word] {
                notes.append(letter)
            } else if word.allSatisfy({ "abcdefg".contains($0) }) {
                // "ebe" is three letters said quickly; "be" is B then E.
                notes.append(contentsOf: word.map { String($0).uppercased() })
            }
            // Anything else ("and", "then") is ignored.
        }
        return notes
    }
}
