import SwiftUI

/// Create or edit one of your own tunings.
struct TuningEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var tunings: TuningStore
    @State private var draft: Tuning
    @State private var typed = ""
    @State private var typedProblem: String?
    @StateObject private var voice = VoiceNotes()

    init(draft: Tuning) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("e.g. Open C6", text: $draft.name)
                }

                Section {
                    Stepper("\(draft.notes.count) strings", value: stringCount, in: 4...8)
                }

                Section {
                    TextField("e.g. B E A D F# B", text: $typed)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(applyTyped)
                    Button("Use these notes", action: applyTyped)
                        .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button {
                        voice.isListening ? voice.stop() : voice.start()
                    } label: {
                        Label(voice.isListening ? "Stop listening" : "Say the notes",
                              systemImage: voice.isListening ? "stop.circle.fill" : "mic.fill")
                    }
                    if voice.isListening || !voice.heard.isEmpty {
                        Text("Heard: \(voice.heard.isEmpty ? "…" : voice.heard)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let problem = voice.problem {
                        Text(problem).font(.footnote).foregroundStyle(.red)
                    }
                    if let typedProblem {
                        Text(typedProblem).font(.footnote).foregroundStyle(.red)
                    }
                } header: {
                    Text("Type the notes")
                } footer: {
                    Text("Say or type the notes, thickest string first, e.g. “E B E F sharp B E”. If one is wrong, change it in the note menus below.\n\nThickest string first, separated by spaces. Use # for sharp and b for flat (Eb, F#). Add a number to fix the octave, like B1 or E2; without one each note goes above the one before.")
                }

                Section {
                    HStack {
                        Button("Down a semitone") { shift(-1) }
                        Spacer()
                        Button("Up a semitone") { shift(1) }
                    }
                    .buttonStyle(.borderless)
                } header: {
                    Text("Move every string together")
                } footer: {
                    Text("Handy for tuning a whole shape to a new key, e.g. Standard down to B.")
                }

                Section {
                    ForEach(0..<draft.notes.count, id: \.self) { index in
                        HStack {
                            Text("String \(draft.stringNumber(index: index))")
                            Spacer()
                            Picker("Note", selection: pitchClass(at: index)) {
                                ForEach(0..<12, id: \.self) { pc in
                                    Text(NoteMath.pcName(pc, flats: false)).tag(pc)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            Picker("Octave", selection: octave(at: index)) {
                                ForEach(0...5, id: \.self) { octave in
                                    Text("\(octave)").tag(octave)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                        }
                    }
                } header: {
                    Text("Notes, thickest string first")
                } footer: {
                    Text("Pick each note and its octave. Strings tuned well above their normal pitch can snap.")
                }
            }
            .onAppear {
                voice.onNotes = { notes in typed = notes.joined(separator: " ") }
                voice.onFinish = { applyTyped() }
            }
            .onDisappear { voice.stop() }
            .navigationTitle(draft.name.isEmpty ? "New tuning" : draft.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var saved = draft
                        saved.isCustom = true
                        if saved.name.trimmingCharacters(in: .whitespaces).isEmpty {
                            saved.name = "My tuning"
                        }
                        tunings.addOrUpdate(saved)
                        tunings.selectedID = saved.id
                        dismiss()
                    }
                }
            }
        }
    }

    private func pitchClass(at index: Int) -> Binding<Int> {
        Binding(
            get: { NoteMath.pitchClass(safeNote(index)) },
            set: { newPC in
                guard draft.notes.indices.contains(index) else { return }
                let octaveStart = (safeNote(index) / 12) * 12
                draft.notes[index] = min(76, max(16, octaveStart + newPC))
            }
        )
    }

    private func octave(at index: Int) -> Binding<Int> {
        Binding(
            get: { max(0, min(5, safeNote(index) / 12 - 1)) },
            set: { newOctave in
                guard draft.notes.indices.contains(index) else { return }
                let pc = NoteMath.pitchClass(safeNote(index))
                draft.notes[index] = min(76, max(16, (newOctave + 1) * 12 + pc))
            }
        )
    }

    /// Reads "B E A D F# B" (or "E2 A2 …") into the strings.
    private func applyTyped() {
        let words = typed.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "-" }).map(String.init)
        guard (4...8).contains(words.count) else {
            typedProblem = "Enter between 4 and 8 notes."
            return
        }
        var result: [Int] = []
        for word in words {
            if let exact = NoteMath.parseNote(word) {
                result.append(exact)
            } else if let parsed = NoteMath.parsePitchClassPrefix(Substring(word)), parsed.length == word.count {
                if let previous = result.last {
                    // The nearest matching note above the previous string.
                    var step = (parsed.pc - NoteMath.pitchClass(previous) + 12) % 12
                    if step == 0 { step = 12 }
                    result.append(previous + step)
                } else {
                    // First string: somewhere from A1 up to G#2, where guitar bass strings live.
                    var note = 33 + (parsed.pc - NoteMath.pitchClass(33) + 12) % 12
                    if note > 44 { note -= 12 }
                    result.append(note)
                }
            } else {
                typedProblem = "Couldn't read “\(word)”."
                return
            }
        }
        guard result.allSatisfy({ (16...76).contains($0) }) else {
            typedProblem = "One of those notes is out of range."
            return
        }
        draft.notes = result
        typedProblem = nil
        typed = ""
    }

    private func shift(_ amount: Int) {
        let moved = draft.notes.map { $0 + amount }
        guard moved.allSatisfy({ (16...76).contains($0) }) else { return }
        draft.notes = moved
    }

    private func safeNote(_ index: Int) -> Int {
        draft.notes.indices.contains(index) ? draft.notes[index] : 40
    }

    private func note(at index: Int) -> Binding<Int> {
        Binding(
            get: { safeNote(index) },
            set: { newValue in
                if draft.notes.indices.contains(index) { draft.notes[index] = newValue }
            }
        )
    }

    private var stringCount: Binding<Int> {
        Binding(
            get: { draft.notes.count },
            set: { newCount in
                while draft.notes.count < newCount {
                    // New strings go on the thin side, a fourth above the last one.
                    draft.notes.append((draft.notes.last ?? 40) + 5)
                }
                while draft.notes.count > newCount {
                    draft.notes.removeLast()
                }
            }
        )
    }
}
