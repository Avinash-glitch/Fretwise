import Foundation

/// One string's change when moving between tunings.
struct StringMove: Identifiable {
    let id: Int              // string index, 0 = lowest (thickest) string
    let stringNumber: Int    // 6 = low E on a guitar
    let from: Double         // MIDI, may be fractional when measured from the guitar
    let to: Int
    let warning: String?

    var semitones: Double { Double(to) - from }
    var needsChange: Bool { abs(semitones) >= 0.15 }

    var directionText: String {
        guard needsChange else { return "Already there" }
        let amount = abs(semitones)
        let rounded = abs(amount - amount.rounded()) < 0.15
            ? String(Int(amount.rounded()))
            : String(format: "%.1f", amount)
        let unit = rounded == "1" ? "semitone" : "semitones"
        return "\(semitones > 0 ? "Up" : "Down") \(rounded) \(unit)"
    }

    var fromName: String { NoteMath.name(midi: Int(from.rounded())) }
    var toName: String { NoteMath.name(midi: to) }
}

struct RetunePlan {
    let moves: [StringMove]
    /// String indexes in the order to tune them.
    let order: [Int]

    var totalSemitones: Double { moves.reduce(0) { $0 + abs($1.semitones) } }
    var changedCount: Int { moves.filter(\.needsChange).count }
}

enum RetunePlanner {
    /// Works out how to get from where the strings are now to a target tuning.
    /// - Parameters:
    ///   - current: what each string is at now (MIDI, can be fractional)
    ///   - target: the tuning you want
    ///   - reference: the normal pitch for these strings, used to warn about risky tension
    static func plan(current: [Double], target: Tuning, reference: Tuning? = nil) -> RetunePlan {
        let count = min(current.count, target.notes.count)
        let ref = reference ?? defaultReference(stringCount: target.stringCount)
        var moves: [StringMove] = []
        for i in 0..<count {
            let to = target.notes[i]
            var warning: String?
            if let ref, i < ref.notes.count {
                let aboveNormal = to - ref.notes[i]
                if aboveNormal >= 3 {
                    warning = "\(aboveNormal) semitones above normal: high snap risk. Consider lighter strings."
                } else if aboveNormal == 2 {
                    warning = "2 semitones above normal: go slowly, the string is under extra tension."
                } else if aboveNormal <= -5 {
                    warning = "Very slack: may buzz or go out of tune. Heavier strings help."
                }
            }
            moves.append(StringMove(id: i, stringNumber: target.stringNumber(index: i),
                                    from: current[i], to: to, warning: warning))
        }

        // Outside-in order keeps tension on the neck balanced: 6, 1, 5, 2, 4, 3.
        var order: [Int] = []
        var low = 0, high = count - 1
        while low <= high {
            order.append(low)
            if high != low { order.append(high) }
            low += 1
            high -= 1
        }
        order = order.filter { moves[$0].needsChange }
        return RetunePlan(moves: moves, order: order)
    }

    /// Tunings sorted by how little turning they need from where you are now.
    static func nearest(from current: [Double], in tunings: [Tuning]) -> [(tuning: Tuning, plan: RetunePlan)] {
        tunings
            .filter { $0.stringCount == current.count }
            .map { (tuning: $0, plan: plan(current: current, target: $0)) }
            .sorted { $0.plan.totalSemitones < $1.plan.totalSemitones }
    }

    static func defaultReference(stringCount: Int) -> Tuning? {
        Tuning.builtIn.first { $0.stringCount == stringCount }
    }
}
