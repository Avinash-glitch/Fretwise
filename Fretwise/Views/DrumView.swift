import SwiftUI

struct DrumPreset: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var targetMidi: Int

    /// Starting points only: tune to taste and to the songs you play.
    static let defaultKit: [DrumPreset] = [
        DrumPreset(name: "Kick", targetMidi: 33),       // A1  ≈ 55 Hz
        DrumPreset(name: "Snare", targetMidi: 57),      // A3  ≈ 220 Hz
        DrumPreset(name: "Rack tom 1", targetMidi: 50), // D3  ≈ 147 Hz
        DrumPreset(name: "Rack tom 2", targetMidi: 47), // B2  ≈ 123 Hz
        DrumPreset(name: "Floor tom", targetMidi: 41)   // F2  ≈ 87 Hz
    ]
}

final class DrumKitStore: ObservableObject {
    @Published var drums: [DrumPreset] { didSet { save() } }
    private let key = "drumKit"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([DrumPreset].self, from: data), !saved.isEmpty {
            drums = saved
        } else {
            drums = DrumPreset.defaultKit
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(drums) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct DrumView: View {
    enum Mode: String, CaseIterable { case pitch = "Drum pitch", lugs = "Even out lugs" }

    @EnvironmentObject private var audio: AudioInput
    @AppStorage("referenceA4") private var a4: Double = 440
    @StateObject private var kit = DrumKitStore()

    @State private var mode: Mode = .pitch
    @State private var selectedDrum: UUID?
    @State private var lastPitch: Double?
    @State private var lugCount = 8
    @State private var lugPitches: [Double?] = Array(repeating: nil, count: 8)
    @State private var currentLug = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if audio.permissionDenied { MicrophoneDeniedBanner() }

                    Picker("Mode", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    switch mode {
                    case .pitch: pitchMode
                    case .lugs: lugMode
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle("Drums")
        }
        .onAppear {
            audio.mode = .drums
            if selectedDrum == nil { selectedDrum = kit.drums.first?.id }
        }
        .onDisappear { audio.mode = .strings }
        .onChange(of: audio.lastHit) { handleHit() }
        .onChange(of: lugCount) { resetLugs() }
    }

    // MARK: Pitch mode

    private var selectedIndex: Int? {
        kit.drums.firstIndex { $0.id == selectedDrum }
    }

    @ViewBuilder
    private var pitchMode: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(kit.drums) { drum in
                    Button {
                        selectedDrum = drum.id
                        lastPitch = nil
                    } label: {
                        VStack {
                            Text(drum.name).font(.subheadline.bold())
                            Text(NoteMath.name(midi: drum.targetMidi)).font(.caption)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(drum.id == selectedDrum ? Color.accentColor.opacity(0.3) : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }

        if let index = selectedIndex {
            let drum = kit.drums[index]
            VStack(spacing: 12) {
                Stepper(value: $kit.drums[index].targetMidi, in: 24...72) {
                    Text("Target: \(NoteMath.name(midi: drum.targetMidi))  (\(hz(NoteMath.frequency(midi: Double(drum.targetMidi), a4: a4))))")
                }
                .padding(.horizontal)

                if let lastPitch {
                    let midi = NoteMath.midi(frequency: lastPitch, a4: a4)
                    let cents = (midi - Double(drum.targetMidi)) * 100
                    Text(hz(lastPitch))
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                    Text("Nearest note \(NoteMath.name(midi: Int(midi.rounded())))")
                        .foregroundStyle(.secondary)
                    CentsMeter(cents: cents)
                        .frame(height: 36)
                        .padding(.horizontal, 32)
                    drumAdvice(cents: cents)
                } else {
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 56))
                        .foregroundStyle(.secondary)
                    Text("Hit the centre of the \(drum.name.lowercased())")
                        .font(.title3)
                    Text("Hold the phone 5 to 10 cm above the head. Mute the other drums.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                }
            }
        }

        Text("Target notes are starting points. Drums read less precisely than strings, so trust your ears too.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal)
    }

    @ViewBuilder
    private func drumAdvice(cents: Double) -> some View {
        if abs(cents) <= 25 {
            Label("On target", systemImage: "checkmark.circle.fill")
                .font(.title2.bold()).foregroundStyle(.green)
        } else if cents < 0 {
            Label("Too low: tighten every rod evenly", systemImage: "arrow.up.circle.fill")
                .font(.headline).foregroundStyle(.orange)
        } else {
            Label("Too high: loosen every rod evenly", systemImage: "arrow.down.circle.fill")
                .font(.headline).foregroundStyle(.blue)
        }
        Text(abs(cents) > 100
             ? "About \(Int((abs(cents) / 100).rounded())) semitone(s) off"
             : "\(Int(abs(cents).rounded())) cents off")
            .foregroundStyle(.secondary)
    }

    // MARK: Lug mode

    /// The pitch everything is compared with: the middle reading.
    private var lugReference: Double? {
        let values = lugPitches.compactMap { $0 }.sorted()
        guard !values.isEmpty else { return nil }
        return values[values.count / 2]
    }

    private func lugCents(_ index: Int) -> Double? {
        guard index < lugPitches.count, let pitch = lugPitches[index], let ref = lugReference else { return nil }
        return 1200 * log2(pitch / ref)
    }

    @ViewBuilder
    private var lugMode: some View {
        Stepper("\(lugCount) tension rods", value: $lugCount, in: 4...12)
            .padding(.horizontal)

        LugCircle(count: lugCount, current: currentLug, cents: (0..<lugCount).map { lugCents($0) }) { tapped in
            currentLug = tapped
        }
        .frame(width: 260, height: 260)

        Text("Tap the head about 2–3 cm in front of rod \(currentLug + 1). The app moves to the next rod after each hit.")
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .padding(.horizontal)

        VStack(spacing: 6) {
            ForEach(0..<lugCount, id: \.self) { index in
                HStack {
                    Text("Rod \(index + 1)").frame(width: 60, alignment: .leading)
                    Text(index < lugPitches.count ? (lugPitches[index].map { hz($0) } ?? "–") : "–")
                        .font(.body.monospaced())
                        .frame(width: 90, alignment: .leading)
                    Spacer()
                    if let cents = lugCents(index) {
                        Text(lugAdvice(cents))
                            .foregroundStyle(abs(cents) < 15 ? Color.green : (cents < 0 ? Color.orange : Color.blue))
                    }
                }
                .font(.subheadline)
            }
        }
        .padding(.horizontal)

        Button("Start again", role: .destructive) { resetLugs() }
            .buttonStyle(.bordered)
    }

    private func lugAdvice(_ cents: Double) -> String {
        if abs(cents) < 15 { return "Even" }
        let size = abs(cents) > 60 ? "" : " a little"
        return cents < 0 ? "Tighten\(size)" : "Loosen\(size)"
    }

    // MARK: Hits

    private func handleHit() {
        guard let hit = audio.lastHit else { return }
        switch mode {
        case .pitch:
            lastPitch = hit.frequency
        case .lugs:
            guard currentLug < lugPitches.count else { return }
            lugPitches[currentLug] = hit.frequency
            currentLug = (currentLug + 1) % lugCount
        }
    }

    private func resetLugs() {
        lugPitches = Array(repeating: nil, count: lugCount)
        currentLug = 0
    }

    private func hz(_ value: Double) -> String {
        String(format: "%.1f Hz", value)
    }
}

/// Tension rods drawn round the drum, coloured by how far each one is from the rest.
private struct LugCircle: View {
    let count: Int
    let current: Int
    let cents: [Double?]
    let onTap: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let radius = size / 2 - 24
            let centre = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                Circle()
                    .stroke(.secondary, lineWidth: 2)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(centre)
                ForEach(0..<count, id: \.self) { index in
                    let angle = Double(index) / Double(count) * 2 * .pi - .pi / 2
                    Button { onTap(index) } label: {
                        Text("\(index + 1)")
                            .font(.headline)
                            .frame(width: 40, height: 40)
                            .background(colour(index), in: Circle())
                            .overlay(Circle().stroke(index == current ? Color.primary : .clear, lineWidth: 3))
                    }
                    .buttonStyle(.plain)
                    .position(x: centre.x + radius * cos(angle), y: centre.y + radius * sin(angle))
                }
            }
        }
    }

    private func colour(_ index: Int) -> Color {
        guard index < cents.count, let value = cents[index] else { return Color(.secondarySystemBackground) }
        if abs(value) < 15 { return .green.opacity(0.5) }
        return value < 0 ? .orange.opacity(0.6) : .blue.opacity(0.5)
    }
}
