import SwiftUI

/// Everything worked out for one search, so the screen doesn't recompute it while drawing.
struct ChordAnalysis {
    var title: String
    var subtitle: String?
    var chord: Chord?
    var otherNames: [String] = []
    var notes: [String] = []
    var shapes: [Voicing] = []
    var family: ChordEngine.Family?
    var familyShapes: [String: Voicing] = [:]
    var anchor: Voicing?
    var message: String?

    static func make(query: String, tuning: Tuning) -> ChordAnalysis {
        let text = query.trimmingCharacters(in: .whitespaces)

        // A fret shape like x32010?
        if let shape = ChordEngine.parseShape(text, stringCount: tuning.stringCount) {
            let midis = ChordEngine.notes(of: shape, tuning: tuning)
            let names = ChordEngine.identify(midis: midis)
            var result = ChordAnalysis(title: names.first?.name ?? "No standard name")
            result.notes = midis.sorted().map { NoteMath.name(midi: $0) }
            result.shapes = [shape]
            result.anchor = shape
            result.otherNames = Array(names.dropFirst().prefix(3).map(\.name))
            if let chord = names.first {
                result.chord = chord
                result.subtitle = chord.quality.vibe
                result.addFamily(of: chord, tuning: tuning, anchor: shape)
            } else {
                result.message = "These notes don't form a common chord. Try adding or removing a string."
            }
            return result
        }

        // Otherwise a chord name like Cmaj7.
        if let chord = ChordEngine.parse(name: text) {
            var result = ChordAnalysis(title: chord.name, subtitle: chord.quality.vibe, chord: chord)
            result.notes = chord.toneNames
            result.shapes = ChordEngine.voicings(for: chord, tuning: tuning, limit: 4)
            result.anchor = result.shapes.first
            if result.shapes.isEmpty {
                result.message = "No easy shape found in \(tuning.name)."
            }
            result.addFamily(of: chord, tuning: tuning, anchor: result.anchor)
            return result
        }

        var result = ChordAnalysis(title: "Not recognised")
        result.message = "Type a chord name like Cmaj7, F#m or G/B, or a shape like x32010 (one entry per string, low string first)."
        return result
    }

    private mutating func addFamily(of chord: Chord, tuning: Tuning, anchor: Voicing?) {
        let family = ChordEngine.family(of: chord)
        self.family = family
        var shapes: [String: Voicing] = [:]
        let members = family.sections.flatMap(\.members).map(\.chord) + family.progressions.flatMap(\.chords)
        for member in members where shapes[member.name] == nil {
            if let v = ChordEngine.closestVoicing(for: member, tuning: tuning, from: anchor) {
                shapes[member.name] = v
            }
        }
        familyShapes = shapes
    }
}

struct ChordView: View {
    @EnvironmentObject private var tunings: TuningStore
    @EnvironmentObject private var router: AppRouter
    @State private var query = ""
    @State private var analysis: ChordAnalysis?
    @State private var isWorking = false
    @FocusState private var fieldFocused: Bool

    private let examples = ["G", "Cmaj7", "Am7", "Dsus4", "F#m", "x32010", "022000"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    searchField
                    if isWorking {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if let analysis {
                        ChordResultView(analysis: analysis, onSelect: search)
                    } else {
                        intro
                    }
                }
                .padding()
            }
            .navigationTitle("Chords")
            .scrollDismissesKeyboard(.interactively)
        }
        .onChange(of: tunings.selectedID) {
            if !query.isEmpty { search(query) }
        }
        .onAppear { openPendingChord() }
        .onChange(of: router.pendingChordQuery) { openPendingChord() }
    }

    /// A chord sent here from another tab, e.g. the camera.
    private func openPendingChord() {
        guard let pending = router.pendingChordQuery else { return }
        router.pendingChordQuery = nil
        search(pending)
    }

    private var searchField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Chord name or shape, e.g. Cmaj7 or x32010", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($fieldFocused)
                    .submitLabel(.search)
                    .onSubmit { search(query) }
                if !query.isEmpty {
                    Button { query = ""; analysis = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

            Text("Shapes use your tuner's tuning: \(tunings.selected.name) (\(tunings.selected.shortName))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Try one")
                .font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(examples, id: \.self) { example in
                        Button(example) { search(example) }
                            .buttonStyle(.bordered)
                    }
                }
            }
            Text("Type a chord to see how to play it, or type the frets you're holding (low string first, x for muted) to find out what it's called. You'll also get nearby chords that work with it and the mood each one adds.")
                .foregroundStyle(.secondary)
        }
    }

    private func search(_ text: String) {
        query = text
        fieldFocused = false
        let tuning = tunings.selected
        isWorking = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                ChordAnalysis.make(query: text, tuning: tuning)
            }.value
            analysis = result
            isWorking = false
        }
    }
}

private struct ChordResultView: View {
    let analysis: ChordAnalysis
    let onSelect: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header

            if !analysis.shapes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(analysis.shapes.count == 1 ? "Your shape" : "Ways to play it")
                        .font(.headline)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 16) {
                            ForEach(analysis.shapes) { shape in
                                VStack {
                                    ChordDiagramView(voicing: shape)
                                    Text(shape.text).font(.caption.monospaced())
                                }
                            }
                        }
                    }
                }
            }

            if let message = analysis.message {
                Text(message).foregroundStyle(.secondary)
            }

            if let family = analysis.family {
                ForEach(family.sections) { section in
                    if !section.members.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(section.title).font(.headline)
                            ForEach(section.members) { member in
                                FamilyRow(member: member,
                                          shape: analysis.familyShapes[member.chord.name],
                                          anchor: analysis.anchor) {
                                    onSelect(member.chord.name)
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Progressions to try in \(family.keyName)").font(.headline)
                    ForEach(family.progressions) { progression in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(progression.name).font(.subheadline.bold())
                                Spacer()
                                Text(progression.feel).font(.caption).foregroundStyle(.secondary)
                            }
                            HStack(spacing: 6) {
                                ForEach(Array(progression.chords.enumerated()), id: \.offset) { item in
                                    Button(item.element.name) { onSelect(item.element.name) }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                }
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(analysis.title)
                .font(.system(size: 44, weight: .bold, design: .rounded))
            if let subtitle = analysis.subtitle {
                Text(subtitle).font(.title3).foregroundStyle(.secondary)
            }
            if !analysis.notes.isEmpty {
                Text("Notes: " + analysis.notes.joined(separator: " · "))
                    .font(.subheadline.monospaced())
            }
            if !analysis.otherNames.isEmpty {
                Text("Also called: " + analysis.otherNames.joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct FamilyRow: View {
    let member: ChordEngine.FamilyMember
    let shape: Voicing?
    let anchor: Voicing?
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                if let shape {
                    ChordDiagramView(voicing: shape, width: 56)
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(member.chord.name).font(.headline)
                        Text(member.role)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    }
                    Text(member.vibe)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let shape {
                        Text(moveText(shape))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func moveText(_ shape: Voicing) -> String {
        guard let anchor else { return shape.text }
        let moves = shape.fingersToMove(from: anchor)
        switch moves {
        case 0: return "\(shape.text) · no fingers to move"
        case 1: return "\(shape.text) · move 1 finger"
        default: return "\(shape.text) · move \(moves) fingers"
        }
    }
}
