import SwiftUI

/// "I'm in this tuning, I want that one: what do I turn, and which way?"
struct RetuneView: View {
    var onStartTuning: () -> Void

    @EnvironmentObject private var audio: AudioInput
    @EnvironmentObject private var tunings: TuningStore
    @AppStorage("referenceA4") private var a4: Double = 440
    @AppStorage("retuneFrom") private var fromID: String = Tuning.standard.id
    @AppStorage("retuneTo") private var toID: String = "Drop D"

    @State private var measureMode = false
    @State private var measured: [Double?] = []
    @State private var listeningString: Int?

    init(onStartTuning: @escaping () -> Void) {
        self.onStartTuning = onStartTuning
    }

    private var fromTuning: Tuning { tunings.tuning(id: fromID) ?? .standard }
    private var toTuning: Tuning { tunings.tuning(id: toID) ?? .standard }

    /// Where each string is right now: measured if you've measured it, otherwise the "from" tuning.
    private var currentNotes: [Double] {
        fromTuning.notes.indices.map { index in
            if measureMode, index < measured.count, let value = measured[index] { return value }
            return Double(fromTuning.notes[index])
        }
    }

    private var stringCountsMatch: Bool { fromTuning.stringCount == toTuning.stringCount }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TuningPickerRow(title: measureMode ? "Normally in" : "From", selection: $fromID)
                    TuningPickerRow(title: "To", selection: $toID)
                    Toggle("Measure my strings first", isOn: $measureMode)
                } footer: {
                    Text(measureMode
                         ? "Pluck each string and tap Use. The plan then starts from where your strings really are."
                         : "Turn on measuring if the guitar might be out of tune or half-way between tunings.")
                }

                if measureMode {
                    MeasureSection(tuning: fromTuning, measured: $measured,
                                   listeningString: $listeningString,
                                   liveMidi: audio.frequency.map { NoteMath.midi(frequency: $0, a4: a4) })
                }

                if stringCountsMatch {
                    planSections
                } else {
                    Section {
                        Text("These two tunings have a different number of strings.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Retune")
            .onAppear {
                audio.mode = .strings
                if measured.count != fromTuning.stringCount { resetMeasurements() }
            }
            .onChange(of: fromID) { resetMeasurements() }
        }
    }

    @ViewBuilder
    private var planSections: some View {
        let plan = RetunePlanner.plan(current: currentNotes, target: toTuning)

        Section {
            if plan.order.isEmpty {
                Label("Nothing to change: you're already there.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                ForEach(Array(plan.order.enumerated()), id: \.element) { item in
                    MoveRow(step: item.offset + 1, move: plan.moves[item.element])
                }
            }
        } header: {
            Text(plan.order.isEmpty ? "Plan" : "Plan · \(plan.changedCount) of \(plan.moves.count) strings")
        } footer: {
            if !plan.order.isEmpty {
                Text("Order works from the outside strings in, to keep the neck tension even. Changing one string nudges the others, so finish with a quick check of every string.")
            }
        }

        let unchanged = plan.moves.filter { !$0.needsChange }
        if !unchanged.isEmpty && !plan.order.isEmpty {
            Section("Leave as is") {
                ForEach(unchanged) { move in
                    HStack {
                        Text("String \(move.stringNumber)")
                        Spacer()
                        Text(move.toName).font(.body.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
        }

        if !plan.order.isEmpty {
            Section {
                Button {
                    tunings.selectedID = toTuning.id
                    onStartTuning()
                } label: {
                    Label("Tune to \(toTuning.name) now", systemImage: "tuningfork")
                }
            }
        }

        Section {
            let nearest = RetunePlanner.nearest(from: currentNotes, in: tunings.all)
                .filter { $0.tuning.id != toTuning.id && $0.plan.changedCount > 0 }
                .prefix(5)
            ForEach(Array(nearest), id: \.tuning.id) { option in
                Button {
                    toID = option.tuning.id
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(option.tuning.name)
                            Text(option.tuning.shortName)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(option.plan.changedCount) string\(option.plan.changedCount == 1 ? "" : "s")")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Quickest tunings to reach from here")
        }
    }

    private func resetMeasurements() {
        measured = Array(repeating: nil, count: fromTuning.stringCount)
        listeningString = nil
    }
}

// MARK: - Pieces

private struct TuningPickerRow: View {
    let title: String
    @Binding var selection: String
    @EnvironmentObject private var tunings: TuningStore

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(tunings.all) { tuning in
                Text(tuning.name).tag(tuning.id)
            }
        }
    }
}

private struct MoveRow: View {
    let step: Int
    let move: StringMove

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(step)")
                .font(.headline)
                .frame(width: 26, height: 26)
                .background(.quaternary, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text("String \(move.stringNumber):  \(move.fromName) → \(move.toName)")
                    .font(.headline)
                Label(move.directionText,
                      systemImage: move.semitones > 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                    .foregroundStyle(move.semitones > 0 ? Color.orange : Color.blue)
                if let warning = move.warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct MeasureSection: View {
    let tuning: Tuning
    @Binding var measured: [Double?]
    @Binding var listeningString: Int?
    let liveMidi: Double?

    var body: some View {
        Section("Your strings right now") {
            ForEach(tuning.notes.indices, id: \.self) { index in
                HStack {
                    Text("String \(tuning.stringNumber(index: index))")
                    Spacer()
                    if listeningString == index {
                        Text(liveMidi.map { describe($0) } ?? "Pluck it…")
                            .font(.body.monospaced())
                            .foregroundStyle(.orange)
                        Button("Use") {
                            if let liveMidi, index < measured.count {
                                measured[index] = liveMidi
                                listeningString = index + 1 < tuning.stringCount ? index + 1 : nil
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(liveMidi == nil)
                    } else {
                        Text(index < measured.count ? (measured[index].map { describe($0) } ?? "not measured") : "not measured")
                            .font(.body.monospaced())
                            .foregroundStyle(.secondary)
                        Button("Listen") { listeningString = index }
                            .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    /// "D2 +12¢"
    private func describe(_ midi: Double) -> String {
        let nearest = Int(midi.rounded())
        let cents = Int(((midi - Double(nearest)) * 100).rounded())
        let sign = cents >= 0 ? "+" : ""
        return "\(NoteMath.name(midi: nearest)) \(sign)\(cents)¢"
    }
}
