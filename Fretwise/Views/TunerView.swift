import SwiftUI

/// What the tuner thinks you're playing and what to do about it.
struct TunerReading {
    enum Advice: Equatable {
        case inTune
        case up(String)
        case down(String)
    }

    let midi: Double
    let stringIndex: Int
    let target: Int

    init(frequency: Double, tuning: Tuning, manualString: Int?, a4: Double) {
        let midi = NoteMath.midi(frequency: frequency, a4: a4)
        self.midi = midi
        let index: Int
        if let manualString, tuning.notes.indices.contains(manualString) {
            index = manualString
        } else {
            // Auto: the string whose target note is closest to what we hear.
            index = tuning.notes.indices.min { a, b in
                abs(Double(tuning.notes[a]) - midi) < abs(Double(tuning.notes[b]) - midi)
            } ?? 0
        }
        stringIndex = index
        target = tuning.notes[index]
    }

    var cents: Double { (midi - Double(target)) * 100 }
    var heardNoteName: String { NoteMath.name(midi: Int(midi.rounded())) }

    var advice: Advice {
        let c = cents
        if abs(c) <= 5 { return .inTune }
        let text: String
        if abs(c) > 50 {
            let semitones = max(1, Int((abs(c) / 100).rounded()))
            text = "about \(semitones) semitone\(semitones == 1 ? "" : "s")"
        } else {
            text = "a little (\(Int(abs(c).rounded())) cents)"
        }
        return c < 0 ? .up(text) : .down(text)
    }
}

struct TunerView: View {
    @EnvironmentObject private var audio: AudioInput
    @EnvironmentObject private var tunings: TuningStore
    @AppStorage("referenceA4") private var a4: Double = 440

    @State private var manualString: Int?
    @State private var tunedStrings: Set<Int> = []
    @State private var inTuneSince: Date?
    @State private var showPicker = false
    /// The last note heard. It stays on screen until the next pluck.
    @State private var heldFrequency: Double?

    private var tuning: Tuning { tunings.selected }

    private var reading: TunerReading? {
        guard let frequency = heldFrequency else { return nil }
        return TunerReading(frequency: frequency, tuning: tuning, manualString: manualString, a4: a4)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if audio.permissionDenied { MicrophoneDeniedBanner() }

                TuningButton(showPicker: $showPicker)
                Text("Engine: \(audio.usingAudioKit ? "AudioKit" : "Built-in")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Spacer()

                ReadingDisplay(reading: reading, tuning: tuning, isLive: audio.frequency != nil)

                Spacer()

                StringSelector(tuning: tuning,
                               activeString: reading?.stringIndex,
                               manualString: $manualString,
                               tunedStrings: tunedStrings)
                    .padding(.bottom)
            }
            .navigationTitle("Tuner")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Section("Reference pitch: A4 = \(Int(a4)) Hz") {
                            Button("Raise to \(Int(a4) + 1) Hz") { a4 = min(450, a4 + 1) }
                            Button("Lower to \(Int(a4) - 1) Hz") { a4 = max(430, a4 - 1) }
                            Button("Reset to 440 Hz") { a4 = 440 }
                        }
                        Section("Pitch engine") {
                            Button {
                                audio.engineKind = .builtIn
                            } label: {
                                Label("Built-in (YIN)", systemImage: audio.engineKind == .builtIn ? "checkmark" : "circle")
                            }
                            Button {
                                audio.engineKind = .audioKit
                            } label: {
                                Label(AudioInput.audioKitAvailable ? "AudioKit" : "AudioKit (package not added)",
                                      systemImage: audio.engineKind == .audioKit ? "checkmark" : "circle")
                            }
                            .disabled(!AudioInput.audioKitAvailable)
                        }
                        Button("Clear ticks") { tunedStrings = [] }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
            }
            .sheet(isPresented: $showPicker) {
                TuningPickerView()
            }
        }
        .onAppear {
            audio.mode = .strings
            updateSearchRange()
        }
        .onDisappear { audio.searchRange = nil }
        .onChange(of: tunings.selectedID) {
            updateSearchRange()
            manualString = nil
            tunedStrings = []
            heldFrequency = nil
        }
        .onChange(of: manualString) { heldFrequency = nil }
        .onChange(of: audio.frequency) {
            if let frequency = audio.frequency { heldFrequency = frequency }
            trackInTune()
        }
    }

    /// Tell the detector which pitches to expect, so it ignores harmonics.
    private func updateSearchRange() {
        let notes = tuning.notes
        guard let low = notes.min(), let high = notes.max() else { return }
        audio.searchRange = (NoteMath.frequency(midi: Double(low), a4: a4),
                             NoteMath.frequency(midi: Double(high), a4: a4))
    }

    /// A string counts as tuned after it has been in tune for just over half a second.
    private func trackInTune() {
        guard audio.frequency != nil, let reading, reading.advice == .inTune else {
            inTuneSince = nil
            return
        }
        if let since = inTuneSince {
            if Date().timeIntervalSince(since) > 0.6 {
                tunedStrings.insert(reading.stringIndex)
            }
        } else {
            inTuneSince = Date()
        }
    }
}

// MARK: - Pieces

private struct TuningButton: View {
    @EnvironmentObject private var tunings: TuningStore
    @Binding var showPicker: Bool

    var body: some View {
        Button {
            showPicker = true
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Text(tunings.selected.name).font(.headline)
                    Image(systemName: "chevron.down").font(.caption)
                }
                Text(tunings.selected.shortName)
                    .font(.subheadline.monospaced())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct ReadingDisplay: View {
    let reading: TunerReading?
    let tuning: Tuning
    let isLive: Bool

    var body: some View {
        VStack(spacing: 16) {
            if let reading {
                Text("String \(tuning.stringNumber(index: reading.stringIndex)) → \(NoteMath.name(midi: reading.target))")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text(reading.heardNoteName)
                    .font(.system(size: 88, weight: .bold, design: .rounded))
                    .foregroundStyle(color(for: reading.advice))
                    .contentTransition(.numericText())
                CentsMeter(cents: reading.cents)
                    .frame(height: 44)
                    .padding(.horizontal, 32)
                AdviceLabel(advice: reading.advice)
                if !isLive {
                    Text("Last note heard · pluck again to update")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: 64))
                    .foregroundStyle(.secondary)
                Text("Pluck a string")
                    .font(.title2)
                Text("Hold the phone near the guitar.\nThe tuner picks the string for you, or tap one below.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(isLive || reading == nil ? 1 : 0.7)
        .animation(.easeOut(duration: 0.15), value: reading?.cents)
    }

    private func color(for advice: TunerReading.Advice) -> Color {
        advice == .inTune ? .green : .primary
    }
}

private struct AdviceLabel: View {
    let advice: TunerReading.Advice

    var body: some View {
        switch advice {
        case .inTune:
            Label("In tune", systemImage: "checkmark.circle.fill")
                .font(.title2.bold())
                .foregroundStyle(.green)
        case .up(let amount):
            VStack {
                Label("Tune UP", systemImage: "arrow.up.circle.fill")
                    .font(.title2.bold())
                    .foregroundStyle(.orange)
                Text(amount).foregroundStyle(.secondary)
            }
        case .down(let amount):
            VStack {
                Label("Tune DOWN", systemImage: "arrow.down.circle.fill")
                    .font(.title2.bold())
                    .foregroundStyle(.blue)
                Text(amount).foregroundStyle(.secondary)
            }
        }
    }
}

/// A needle from -50 to +50 cents. Readings further out pin to the edge.
struct CentsMeter: View {
    let cents: Double

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let clamped = max(-50, min(50, cents))
            let x = width / 2 + CGFloat(clamped / 50) * (width / 2)
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary).frame(height: 8)
                    .frame(maxHeight: .infinity)
                Rectangle().fill(.green.opacity(0.35))
                    .frame(width: width * 0.1, height: 8)
                    .position(x: width / 2, y: geo.size.height / 2)
                Rectangle().fill(.secondary)
                    .frame(width: 1, height: geo.size.height)
                    .position(x: width / 2, y: geo.size.height / 2)
                Capsule()
                    .fill(abs(cents) <= 5 ? Color.green : Color.orange)
                    .frame(width: 6, height: geo.size.height)
                    .position(x: x, y: geo.size.height / 2)
            }
        }
        .accessibilityLabel("\(Int(cents.rounded())) cents")
    }
}

private struct StringSelector: View {
    let tuning: Tuning
    let activeString: Int?
    @Binding var manualString: Int?
    let tunedStrings: Set<Int>

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(tuning.notes.indices, id: \.self) { index in
                    Button {
                        manualString = manualString == index ? nil : index
                    } label: {
                        VStack(spacing: 2) {
                            Text(NoteMath.pcName(tuning.notes[index]))
                                .font(.headline)
                            Text("\(tuning.stringNumber(index: index))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Image(systemName: tunedStrings.contains(index) ? "checkmark.circle.fill" : "circle")
                                .font(.caption)
                                .foregroundStyle(tunedStrings.contains(index) ? Color.green : Color.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(background(for: index), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(manualString == nil ? "Auto: listening for any string" : "Locked to one string · tap it again for auto")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
    }

    private func background(for index: Int) -> Color {
        if manualString == index { return .accentColor.opacity(0.35) }
        if activeString == index { return .accentColor.opacity(0.15) }
        return Color(.secondarySystemBackground)
    }
}
