import CoreGraphics
import Foundation

/// Where the guitar neck is in the camera picture.
///
/// You tap four points: the thickest and thinnest strings at the nut, and the same two
/// strings at a reference fret (the 5th by default, where most guitars have a dot).
/// Every other fret follows from the rule all guitars use: fret n sits at
/// scaleLength × (1 − 2^(−n/12)) from the nut.
///
/// Points are normalised to the picture as you see it (0...1, top-left origin).
struct NeckCalibration: Codable, Equatable {
    var thickAtNut: CGPoint
    var thinAtNut: CGPoint
    var thickAtFret: CGPoint
    var thinAtFret: CGPoint
    var referenceFret: Int

    static let maxFret = 15

    // MARK: Neck coordinates
    // u runs along the neck: 0 = nut, 1 = reference fret.
    // v runs across it: 0 = thickest string, 1 = thinnest.

    func point(u: Double, v: Double) -> CGPoint {
        let a = thickAtNut, b = thinAtNut, c = thickAtFret, d = thinAtFret
        let ex = a.x - b.x - c.x + d.x
        let ey = a.y - b.y - c.y + d.y
        return CGPoint(x: a.x + u * (c.x - a.x) + v * (b.x - a.x) + u * v * ex,
                       y: a.y + u * (c.y - a.y) + v * (b.y - a.y) + u * v * ey)
    }

    /// The reverse of `point(u:v:)`, solved with a few Newton steps.
    func neckCoordinates(of target: CGPoint) -> (u: Double, v: Double)? {
        let a = thickAtNut, b = thinAtNut, c = thickAtFret, d = thinAtFret
        let ex = a.x - b.x - c.x + d.x
        let ey = a.y - b.y - c.y + d.y
        var u = 0.5, v = 0.5
        for _ in 0..<12 {
            let p = point(u: u, v: v)
            let fx = p.x - target.x
            let fy = p.y - target.y
            let dux = (c.x - a.x) + v * ex, duy = (c.y - a.y) + v * ey
            let dvx = (b.x - a.x) + u * ex, dvy = (b.y - a.y) + u * ey
            let det = dux * dvy - dvx * duy
            guard abs(det) > 1e-12 else { return nil }
            u -= (fx * dvy - fy * dvx) / det
            v -= (dux * fy - duy * fx) / det
        }
        guard u.isFinite, v.isFinite else { return nil }
        return (u, v)
    }

    // MARK: Frets

    private func distanceFactor(_ fret: Int) -> Double {
        1 - pow(2, -Double(fret) / 12)
    }

    /// Where fret wire `n` sits on the u axis.
    func u(forFret n: Int) -> Double {
        distanceFactor(n) / distanceFactor(max(1, referenceFret))
    }

    /// Which fret a finger at `u` is pressing: the space between fret n−1 and fret n.
    func fret(forU u: Double) -> Int? {
        guard u > 0 else { return nil }   // behind the nut: that's the headstock
        for n in 1...Self.maxFret where u < self.u(forFret: n) {
            return n
        }
        return nil
    }

    /// Which string a finger at `v` is on (0 = thickest), if it is on the neck at all.
    func string(forV v: Double, stringCount: Int) -> Int? {
        guard stringCount > 1, v > -0.15, v < 1.15 else { return nil }
        let index = Int((v * Double(stringCount - 1)).rounded())
        return min(stringCount - 1, max(0, index))
    }

    // MARK: Saving

    static func load() -> NeckCalibration? {
        guard let data = UserDefaults.standard.data(forKey: "neckCalibration") else { return nil }
        return try? JSONDecoder().decode(NeckCalibration.self, from: data)
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "neckCalibration")
        }
    }
}
