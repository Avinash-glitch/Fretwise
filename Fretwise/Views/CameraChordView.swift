import AVFoundation
import SwiftUI

/// Selfie-camera chord reader: see yourself, play a chord, get its name.
struct CameraChordView: View {
    @EnvironmentObject private var tunings: TuningStore
    @EnvironmentObject private var router: AppRouter
    @StateObject private var camera = CameraModel()

    @State private var calibration: NeckCalibration? = NeckCalibration.load()
    @State private var calibrating = false
    @State private var tappedPoints: [CGPoint] = []
    @State private var referenceFret = 5
    @State private var barre = false
    @State private var smoother = ShapeSmoother()
    @State private var live: CameraReading?
    @State private var stable: CameraReading?

    private var stringCount: Int { tunings.selected.stringCount }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    let rect = videoRect(in: geo.size)
                    ZStack {
                        CameraPreview(session: camera.session, status: camera.status, angle: camera.angle) { layer in
                            camera.attach(previewLayer: layer)
                        }
                        Canvas { context, _ in
                            draw(in: context, rect: rect)
                        }
                        .allowsHitTesting(false)
                        if calibrating {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { location in
                                    handleTap(location, rect: rect)
                                }
                        }
                    }
                }
                .background(Color.black)

                bottomPanel
            }
            .navigationTitle("Camera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        camera.rotate()
                    } label: {
                        Image(systemName: "rotate.right")
                    }
                    .accessibilityLabel("Rotate picture")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(calibrating ? "Cancel" : "Calibrate") {
                        if calibrating {
                            calibrating = false
                            tappedPoints = []
                        } else {
                            startCalibration()
                        }
                    }
                }
            }
        }
        .onAppear {
            camera.start()
            if calibration == nil { startCalibration() }
        }
        .onDisappear { camera.stop() }
        .onChange(of: camera.hands) { update() }
        .onChange(of: barre) { smoother = ShapeSmoother() }
        .onChange(of: tunings.selectedID) { smoother = ShapeSmoother() }
    }

    // MARK: Bottom panel

    @ViewBuilder
    private var bottomPanel: some View {
        VStack(spacing: 10) {
            switch camera.status {
            case .denied:
                Label("Camera access is off", systemImage: "camera.fill").font(.headline)
                Text("Turn it on in Settings › Privacy & Security › Camera.")
                    .foregroundStyle(.secondary)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
            case .unavailable:
                Text("No front camera here (the simulator has none). Run the app on your iPhone.")
                    .foregroundStyle(.secondary)
            default:
                if calibrating {
                    calibrationPanel
                } else {
                    resultPanel
                    Toggle("Index finger is a barre", isOn: $barre)
                        .font(.subheadline)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    @ViewBuilder
    private var calibrationPanel: some View {
        Text("Step \(min(tappedPoints.count + 1, 4)) of 4")
            .font(.caption)
            .foregroundStyle(.secondary)
        Text(calibrationPrompt)
            .font(.headline)
            .multilineTextAlignment(.center)
        Stepper("Marker fret: \(referenceFret)", value: $referenceFret, in: 3...12)
            .disabled(tappedPoints.count >= 2)
        Text("Prop the phone up about a metre away. Hold the guitar still, with the headstock and the marker fret in view.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        if !tappedPoints.isEmpty {
            Button("Start again") { tappedPoints = [] }
                .font(.subheadline)
        }
    }

    private var calibrationPrompt: String {
        switch tappedPoints.count {
        case 0: return "Tap where the THICKEST string meets the nut"
        case 1: return "Tap where the THINNEST string meets the nut"
        case 2: return "Tap the THICKEST string at fret \(referenceFret)"
        default: return "Tap the THINNEST string at fret \(referenceFret)"
        }
    }

    @ViewBuilder
    private var resultPanel: some View {
        if let stable {
            let named = CameraChordReader.name(stable.voicing, tuning: tunings.selected)
            HStack(spacing: 16) {
                ChordDiagramView(voicing: named.voicing, width: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(named.chords.first?.name ?? "Unknown shape")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                    Text(named.voicing.text)
                        .font(.subheadline.monospaced())
                    Text(noteNames(named.voicing))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if named.chords.count > 1 {
                        Text("Also: " + named.chords.dropFirst().prefix(2).map(\.name).joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            Button {
                router.openChord(named.chords.first?.name ?? shapeQuery(named.voicing))
            } label: {
                Label("Chord family & vibes", systemImage: "music.note.list")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        } else {
            Text("Play a chord facing the camera")
                .font(.headline)
            Text("Keep the neck from the headstock to fret \(calibration?.referenceFret ?? 5) in view. Strings with no finger on them count as open.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: Logic

    private func startCalibration() {
        calibrating = true
        tappedPoints = []
        referenceFret = calibration?.referenceFret ?? 5
        live = nil
        stable = nil
    }

    private func handleTap(_ location: CGPoint, rect: CGRect) {
        guard calibrating, rect.width > 0, rect.height > 0, rect.contains(location) else { return }
        tappedPoints.append(CGPoint(x: (location.x - rect.minX) / rect.width,
                                    y: (location.y - rect.minY) / rect.height))
        guard tappedPoints.count == 4 else { return }
        let newCalibration = NeckCalibration(thickAtNut: tappedPoints[0], thinAtNut: tappedPoints[1],
                                             thickAtFret: tappedPoints[2], thinAtFret: tappedPoints[3],
                                             referenceFret: referenceFret)
        newCalibration.save()
        calibration = newCalibration
        calibrating = false
        tappedPoints = []
        smoother = ShapeSmoother()
    }

    private func update() {
        guard let calibration, !calibrating else {
            live = nil
            stable = nil
            return
        }
        let reading = CameraChordReader.read(hands: camera.hands, calibration: calibration,
                                             stringCount: stringCount, barre: barre)
        live = reading
        stable = smoother.add(reading)
    }

    private func noteNames(_ voicing: Voicing) -> String {
        "Notes: " + ChordEngine.notes(of: voicing, tuning: tunings.selected)
            .map { NoteMath.pcName($0) }
            .joined(separator: " ")
    }

    /// "x 3 2 0 1 0", which the Chords tab can read.
    private func shapeQuery(_ voicing: Voicing) -> String {
        voicing.frets.map { fret in fret.map { String($0) } ?? "x" }.joined(separator: " ")
    }

    // MARK: Drawing

    /// Where the camera picture sits inside the view (it's letterboxed, not cropped).
    private func videoRect(in size: CGSize) -> CGRect {
        let image = camera.imageSize
        guard image.width > 0, image.height > 0, size.width > 0, size.height > 0 else {
            return CGRect(origin: .zero, size: size)
        }
        return AVMakeRect(aspectRatio: image, insideRect: CGRect(origin: .zero, size: size))
    }

    private func toView(_ p: CGPoint, _ rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height)
    }

    private func draw(in context: GraphicsContext, rect: CGRect) {
        if calibrating {
            for (index, point) in tappedPoints.enumerated() {
                let p = toView(point, rect)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)),
                             with: .color(.yellow))
                context.draw(Text("\(index + 1)").font(.caption.bold()).foregroundColor(.black), at: p)
            }
            return
        }

        if let calibration {
            let lastFret = min(NeckCalibration.maxFret, calibration.referenceFret + 3)
            let farU = calibration.u(forFret: lastFret)

            // Strings
            for s in 0..<stringCount {
                let v = stringCount > 1 ? Double(s) / Double(stringCount - 1) : 0
                var path = Path()
                path.move(to: toView(calibration.point(u: 0, v: v), rect))
                path.addLine(to: toView(calibration.point(u: farU, v: v), rect))
                context.stroke(path, with: .color(.white.opacity(0.45)), lineWidth: 1)
            }
            // Nut and frets
            for fret in 0...lastFret {
                let u = fret == 0 ? 0 : calibration.u(forFret: fret)
                var path = Path()
                path.move(to: toView(calibration.point(u: u, v: -0.05), rect))
                path.addLine(to: toView(calibration.point(u: u, v: 1.05), rect))
                let isMarker = fret == calibration.referenceFret
                context.stroke(path,
                               with: .color(fret == 0 || isMarker ? .yellow.opacity(0.8) : .white.opacity(0.35)),
                               lineWidth: fret == 0 ? 3 : 1)
            }
        }

        // Every fingertip the camera can see.
        for hand in camera.hands {
            for tip in CameraChordReader.fingertips {
                guard let point = hand[tip] else { continue }
                let p = toView(point, rect)
                context.stroke(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)),
                               with: .color(.white), lineWidth: 2)
            }
        }

        // Fingertips that landed on a string and fret.
        for touch in live?.touches ?? [] {
            let p = toView(touch.point, rect)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)),
                         with: .color(.green))
            let label = "\(tunings.selected.stringNumber(index: touch.string))·\(touch.fret)"
            context.draw(Text(label).font(.caption2.bold()).foregroundColor(.white),
                         at: CGPoint(x: p.x, y: p.y - 18))
        }
    }
}
