import Accelerate

/// YIN pitch detection (de Cheveigné & Kawahara, 2002).
/// Works well on plucked strings down to low bass notes.
struct PitchDetector {
    var threshold: Float = 0.12
    var minFrequency: Double = 30
    var maxFrequency: Double = 1500

    struct Result {
        let frequency: Double
        let confidence: Double   // 0...1
    }

    func detect(_ samples: [Float], sampleRate: Double) -> Result? {
        let maxTau = min(Int(sampleRate / minFrequency), samples.count / 2)
        let minTau = max(2, Int(sampleRate / maxFrequency))
        let window = samples.count - maxTau
        guard window > 0, maxTau > minTau + 2 else { return nil }

        // 1. Difference function: how different the signal is from itself shifted by tau.
        var difference = [Float](repeating: 0, count: maxTau + 1)
        samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            for tau in 1...maxTau {
                var sum: Float = 0
                vDSP_distancesq(base, 1, base + tau, 1, &sum, vDSP_Length(window))
                difference[tau] = sum
            }
        }

        // 2. Cumulative mean normalised difference.
        var normalised = [Float](repeating: 1, count: maxTau + 1)
        var running: Float = 0
        for tau in 1...maxTau {
            running += difference[tau]
            normalised[tau] = running > 0 ? difference[tau] * Float(tau) / running : 1
        }

        // 3. First dip below the threshold, then walk to the bottom of that dip.
        var estimate = -1
        var tau = minTau
        while tau < maxTau {
            if normalised[tau] < threshold {
                while tau + 1 < maxTau && normalised[tau + 1] < normalised[tau] { tau += 1 }
                estimate = tau
                break
            }
            tau += 1
        }
        if estimate < 0 {
            // No clear dip: fall back to the lowest point if it's reasonably confident.
            var best: Float = .infinity
            for t in minTau..<maxTau where normalised[t] < best {
                best = normalised[t]
                estimate = t
            }
            guard estimate > 0, best < 0.35 else { return nil }
        }

        // 4. Parabolic interpolation for sub-sample accuracy.
        var refined = Double(estimate)
        if estimate > 1 && estimate < maxTau {
            let s0 = Double(normalised[estimate - 1])
            let s1 = Double(normalised[estimate])
            let s2 = Double(normalised[estimate + 1])
            let denominator = s0 - 2 * s1 + s2
            if abs(denominator) > 1e-12 {
                refined += 0.5 * (s0 - s2) / denominator
            }
        }
        guard refined > 0 else { return nil }
        let frequency = sampleRate / refined
        guard frequency >= minFrequency, frequency <= maxFrequency else { return nil }
        return Result(frequency: frequency, confidence: Double(max(0, 1 - normalised[estimate])))
    }
}
