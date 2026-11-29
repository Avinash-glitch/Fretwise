import SwiftUI

/// Create or edit one of your own tunings.
struct TuningEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var tunings: TuningStore
    @State private var draft: Tuning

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
                        Stepper(value: note(at: index), in: 16...76) {
                            HStack {
                                Text("String \(draft.stringNumber(index: index))")
                                Spacer()
                                Text(NoteMath.name(midi: safeNote(index)))
                                    .font(.body.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Notes, thickest string first")
                } footer: {
                    Text("Each tap is one semitone. Strings tuned well above their normal pitch can snap.")
                }
            }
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
