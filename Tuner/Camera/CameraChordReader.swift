import CoreGraphics
import Foundation
import Vision

/// A fingertip that landed on a string and fret.
struct FingerTouch: Hashable {
    let point: CGPoint   // where it is on screen (normalised)
    let string: Int      // 0 = thickest
    let fret: Int
}

struct CameraReading: Equatable {
    var voicing: Voicing
    var touches: [FingerTouch]
}

enum CameraChordReader {
    static let fingertips: [VNHumanHandPoseObservation.JointName] = [.indexTip, .middleTip, .ringTip, .littleTip]

    /// Turns the hands the camera sees into a fret shape.
    /// Strings without a finger on them count as open; a barre (if switched on)
    /// fills the index finger's fret across every string it doesn't otherwise cover.
    static func read(hands: [HandJoints], calibration: NeckCalibration,
                     stringCount: Int, barre: Bool) -> CameraReading? {
        // The fretting hand is the one with the most fingertips on the neck.
        var best: [FingerTouch] = []
        for hand in hands {
            var touches: [FingerTouch] = []
            for tip in fingertips {
                guard let point = hand[tip],
                      let coords = calibration.neckCoordinates(of: point),
                      let fret = calibration.fret(forU: coords.u),
                      let string = calibration.string(forV: coords.v, stringCount: stringCount)
                else { continue }
                touches.append(FingerTouch(point: point, string: string, fret: fret))
            }
            if touches.count > best.count { best = touches }
        }
        guard !best.isEmpty else { return nil }

        var frets = [Int?](repeating: 0, count: stringCount)
        for touch in best {
            // Two fingers on one string: the higher fret is the one that sounds.
            frets[touch.string] = max(frets[touch.string] ?? 0, touch.fret)
        }
        if barre, let barreFret = best.map(\.fret).min() {
            for s in 0..<stringCount where (frets[s] ?? 0) < barreFret {
                frets[s] = barreFret
            }
        }
        return CameraReading(voicing: Voicing(frets: frets), touches: best)
    }

    /// Names a shape. If the full shape isn't a clean chord, tries muting the lowest
    /// one or two strings, since many chords (C, D, Am…) don't use them.
    static func name(_ voicing: Voicing, tuning: Tuning) -> (voicing: Voicing, chords: [Chord]) {
        var fallback: (voicing: Voicing, chords: [Chord])?
        for muted in 0...2 {
            var frets = voicing.frets
            for s in 0..<min(muted, frets.count) { frets[s] = nil }
            let candidate = Voicing(frets: frets)
            let chords = ChordEngine.identify(midis: ChordEngine.notes(of: candidate, tuning: tuning))
            if let first = chords.first, first.bass == nil {
                return (candidate, chords)       // root in the bass: a confident name
            }
            if fallback == nil, !chords.isEmpty { fallback = (candidate, chords) }
        }
        return fallback ?? (voicing, [])
    }
}

/// Only reports a shape once it has held steady for a moment, so the name doesn't flicker.
struct ShapeSmoother {
    private var history: [String] = []
    private var readings: [String: CameraReading] = [:]
    private let window = 10

    init() {}

    mutating func add(_ reading: CameraReading?) -> CameraReading? {
        let key = reading?.voicing.text ?? "none"
        history.append(key)
        if history.count > window { history.removeFirst() }
        if let reading { readings[key] = reading }
        readings = readings.filter { history.contains($0.key) }

        var counts: [String: Int] = [:]
        for item in history { counts[item, default: 0] += 1 }
        guard let top = counts.max(by: { $0.value < $1.value }),
              top.value * 10 >= window * 6, top.key != "none" else { return nil }
        return readings[top.key]
    }
}
