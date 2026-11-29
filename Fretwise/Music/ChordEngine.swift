import Foundation

// MARK: - Chord types

struct ChordQuality: Hashable {
    enum Kind { case major, minor, dominant, diminished, augmented, power, suspended }

    let suffix: String
    let intervals: [Int]
    let kind: Kind
    let vibe: String
}

struct Chord: Hashable, Identifiable {
    let root: Int            // pitch class, 0 = C
    let quality: ChordQuality
    var bass: Int? = nil     // slash-chord bass note, e.g. the B in G/B
    var flats: Bool = false  // spell with flats (Bb) instead of sharps (A#)

    var id: String { name }

    var name: String {
        var text = NoteMath.pcName(root, flats: flats) + quality.suffix
        if let bass { text += "/" + NoteMath.pcName(bass, flats: flats) }
        return text
    }

    /// Chord tones in order: root, third, fifth...
    var toneNames: [String] {
        quality.intervals.map { NoteMath.pcName(root + $0, flats: flats) }
    }

    var pitchClasses: Set<Int> {
        var set = Set(quality.intervals.map { NoteMath.pitchClass(root + $0) })
        if let bass { set.insert(bass) }
        return set
    }
}

/// A way to play a chord: one fret per string (nil = muted), lowest string first.
struct Voicing: Hashable, Identifiable {
    let frets: [Int?]
    var id: String { text }

    /// "x32010"; frets of 10 and up are shown in brackets: "x(10)..."
    var text: String {
        frets.map { fret -> String in
            guard let fret else { return "x" }
            return fret < 10 ? String(fret) : "(\(fret))"
        }.joined()
    }

    var lowestFret: Int { frets.compactMap { $0 }.filter { $0 > 0 }.min() ?? 0 }
    var highestFret: Int { frets.compactMap { $0 }.max() ?? 0 }

    /// How many fingers have to land somewhere new when switching from another voicing.
    func fingersToMove(from other: Voicing) -> Int {
        var count = 0
        for i in frets.indices where i < other.frets.count {
            if let fret = frets[i], fret > 0, other.frets[i] != fret { count += 1 }
        }
        return count
    }
}

// MARK: - Library

enum ChordLibrary {
    static let qualities: [ChordQuality] = [
        ChordQuality(suffix: "", intervals: [0, 4, 7], kind: .major, vibe: "Bright, stable, happy"),
        ChordQuality(suffix: "m", intervals: [0, 3, 7], kind: .minor, vibe: "Sad, reflective"),
        ChordQuality(suffix: "7", intervals: [0, 4, 7, 10], kind: .dominant, vibe: "Bluesy, restless, wants to move"),
        ChordQuality(suffix: "maj7", intervals: [0, 4, 7, 11], kind: .major, vibe: "Soft, dreamy, jazzy"),
        ChordQuality(suffix: "m7", intervals: [0, 3, 7, 10], kind: .minor, vibe: "Mellow, smooth, laid back"),
        ChordQuality(suffix: "sus2", intervals: [0, 2, 7], kind: .suspended, vibe: "Open, airy, unresolved"),
        ChordQuality(suffix: "sus4", intervals: [0, 5, 7], kind: .suspended, vibe: "Hanging, waiting to resolve"),
        ChordQuality(suffix: "add9", intervals: [0, 2, 4, 7], kind: .major, vibe: "Shimmering, open, modern"),
        ChordQuality(suffix: "madd9", intervals: [0, 2, 3, 7], kind: .minor, vibe: "Moody, bittersweet"),
        ChordQuality(suffix: "6", intervals: [0, 4, 7, 9], kind: .major, vibe: "Sweet, vintage"),
        ChordQuality(suffix: "m6", intervals: [0, 3, 7, 9], kind: .minor, vibe: "Dark, mysterious"),
        ChordQuality(suffix: "dim", intervals: [0, 3, 6], kind: .diminished, vibe: "Tense, unstable"),
        ChordQuality(suffix: "dim7", intervals: [0, 3, 6, 9], kind: .diminished, vibe: "Very tense, dramatic"),
        ChordQuality(suffix: "m7b5", intervals: [0, 3, 6, 10], kind: .diminished, vibe: "Haunting, jazzy minor"),
        ChordQuality(suffix: "aug", intervals: [0, 4, 8], kind: .augmented, vibe: "Eerie, dreamlike tension"),
        ChordQuality(suffix: "5", intervals: [0, 7], kind: .power, vibe: "Powerful and neutral (power chord)"),
        ChordQuality(suffix: "9", intervals: [0, 2, 4, 7, 10], kind: .dominant, vibe: "Funky, soulful"),
        ChordQuality(suffix: "maj9", intervals: [0, 2, 4, 7, 11], kind: .major, vibe: "Lush, warm, sophisticated"),
        ChordQuality(suffix: "m9", intervals: [0, 2, 3, 7, 10], kind: .minor, vibe: "Smooth, neo-soul"),
        ChordQuality(suffix: "7sus4", intervals: [0, 5, 7, 10], kind: .dominant, vibe: "Floating, gospel-ish tension")
    ]

    /// Other ways people write the same chord type.
    static let aliases: [String: String] = [
        "M": "", "maj": "", "major": "",
        "min": "m", "-": "m", "minor": "m",
        "dom7": "7",
        "M7": "maj7", "Δ": "maj7", "Δ7": "maj7", "ma7": "maj7",
        "min7": "m7", "-7": "m7",
        "sus": "sus4",
        "add2": "add9", "madd2": "madd9", "minadd9": "madd9",
        "min6": "m6",
        "°": "dim", "o": "dim", "°7": "dim7", "o7": "dim7",
        "ø": "m7b5", "ø7": "m7b5", "min7b5": "m7b5", "m7-5": "m7b5",
        "+": "aug",
        "M9": "maj9", "min9": "m9",
        "7sus": "7sus4"
    ]

    static func quality(_ suffix: String) -> ChordQuality? {
        if let q = qualities.first(where: { $0.suffix == suffix }) { return q }
        if let mapped = aliases[suffix] { return qualities.first { $0.suffix == mapped } }
        let lower = suffix.lowercased()
        if let q = qualities.first(where: { $0.suffix == lower }) { return q }
        if let mapped = aliases[lower] { return qualities.first { $0.suffix == mapped } }
        return nil
    }
}

// MARK: - Engine

enum ChordEngine {
    private static let flatRoots: Set<Int> = [1, 3, 5, 8, 10]

    // MARK: Reading input

    /// "Cmaj7", "F#m", "Bb7", "G/B"
    static func parse(name raw: String) -> Chord? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard let rootPart = NoteMath.parsePitchClassPrefix(Substring(text)) else { return nil }
        var rest = String(text.dropFirst(rootPart.length))
        var bass: Int?
        if let slash = rest.firstIndex(of: "/") {
            let bassText = rest[rest.index(after: slash)...]
            guard let parsedBass = NoteMath.parsePitchClassPrefix(bassText),
                  parsedBass.length == bassText.count else { return nil }
            bass = parsedBass.pc
            rest = String(rest[..<slash])
        }
        guard let quality = ChordLibrary.quality(rest) else { return nil }
        let typedFlat = text.dropFirst().first == "b" || text.dropFirst().first == "♭"
        let typedSharp = text.dropFirst().first == "#" || text.dropFirst().first == "♯"
        let flats = typedFlat || (!typedSharp && flatRoots.contains(rootPart.pc))
        return Chord(root: rootPart.pc, quality: quality, bass: bass == rootPart.pc ? nil : bass, flats: flats)
    }

    /// "x32010", "x-3-2-0-1-0", "8 10 10 9 8 8". Must have one entry per string.
    static func parseShape(_ raw: String, stringCount: Int) -> Voicing? {
        let text = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty,
              text.allSatisfy({ "x0123456789 -,".contains($0) }) else { return nil }
        let separated = text.contains(" ") || text.contains("-") || text.contains(",")
        let parts: [String] = separated
            ? text.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "," }).map(String.init)
            : text.map { String($0) }
        guard parts.count == stringCount else { return nil }
        var frets: [Int?] = []
        for part in parts {
            if part == "x" { frets.append(nil) }
            else if let fret = Int(part), fret >= 0, fret <= 24 { frets.append(fret) }
            else { return nil }
        }
        guard frets.contains(where: { $0 != nil }) else { return nil }
        return Voicing(frets: frets)
    }

    static func notes(of voicing: Voicing, tuning: Tuning) -> [Int] {
        voicing.frets.enumerated().compactMap { index, fret in
            guard let fret, index < tuning.notes.count else { return nil }
            return tuning.notes[index] + fret
        }
    }

    // MARK: Naming

    /// Best names for a set of notes, most likely first.
    static func identify(midis: [Int]) -> [Chord] {
        guard let lowest = midis.min() else { return [] }
        let pcs = Set(midis.map { NoteMath.pitchClass($0) })
        let bass = NoteMath.pitchClass(lowest)
        var results: [(score: Double, chord: Chord)] = []
        for (index, quality) in ChordLibrary.qualities.enumerated() {
            for root in 0..<12 {
                let full = Set(quality.intervals.map { NoteMath.pitchClass(root + $0) })
                var score: Double
                if full == pcs {
                    score = 0
                } else if quality.intervals.count >= 4, quality.intervals.contains(7),
                          Set(quality.intervals.filter { $0 != 7 }.map { NoteMath.pitchClass(root + $0) }) == pcs {
                    score = 10   // same chord with the fifth left out
                } else {
                    continue
                }
                if root != bass { score += 5 }
                score += Double(index) * 0.1
                let chord = Chord(root: root, quality: quality,
                                  bass: root == bass ? nil : bass,
                                  flats: flatRoots.contains(root))
                results.append((score: score, chord: chord))
            }
        }
        return results.sorted { $0.score < $1.score }.map { $0.chord }
    }

    // MARK: Finding shapes

    /// Playable shapes for a chord in a tuning, easiest first.
    static func voicings(for chord: Chord, tuning: Tuning, limit: Int = 6) -> [Voicing] {
        let pcs = chord.pitchClasses
        var required = pcs
        if chord.quality.intervals.count >= 4, chord.quality.intervals.contains(7) {
            required.remove(NoteMath.pitchClass(chord.root + 7))   // the fifth is optional
        }
        let bass = chord.bass ?? chord.root
        let n = tuning.stringCount
        let minSounding = chord.quality.intervals.count <= 2 ? 2 : min(4, n)

        var scored: [(score: Double, voicing: Voicing)] = []
        var seen = Set<[Int]>()

        for position in 0...9 {
            var options: [[Int?]] = []
            for s in 0..<n {
                var choices: [Int?] = [nil]
                let frets = [0] + Array(max(1, position)...(position + 3))
                for fret in frets where pcs.contains(NoteMath.pitchClass(tuning.notes[s] + fret)) {
                    if !choices.contains(fret) { choices.append(fret) }
                }
                options.append(choices)
            }

            var current = [Int?](repeating: nil, count: n)
            func walk(_ s: Int) {
                if s == n {
                    guard let value = ChordEngine.score(current, tuning: tuning, bass: bass,
                                                        required: required, minSounding: minSounding) else { return }
                    let key = current.map { $0 ?? -1 }
                    if seen.insert(key).inserted {
                        scored.append((score: value, voicing: Voicing(frets: current)))
                    }
                    return
                }
                for choice in options[s] {
                    current[s] = choice
                    walk(s + 1)
                }
            }
            walk(0)
        }

        scored.sort { $0.score == $1.score ? $0.voicing.text < $1.voicing.text : $0.score < $1.score }

        // Drop shapes that are just an earlier shape with a string muted.
        var picked: [Voicing] = []
        for candidate in scored.map({ $0.voicing }) {
            let isSubShape = picked.contains { chosen in
                candidate.frets.indices.allSatisfy { candidate.frets[$0] == nil || candidate.frets[$0] == chosen.frets[$0] }
            }
            if !isSubShape { picked.append(candidate) }
            if picked.count >= limit { break }
        }
        return picked
    }

    /// The shape of `chord` that is easiest to reach from where your hand already is.
    static func closestVoicing(for chord: Chord, tuning: Tuning, from: Voicing?) -> Voicing? {
        let options = voicings(for: chord, tuning: tuning, limit: 10)
        guard let from else { return options.first }
        return options.enumerated().min { a, b in
            cost(a.element, rank: a.offset, from: from) < cost(b.element, rank: b.offset, from: from)
        }?.element
    }

    private static func cost(_ v: Voicing, rank: Int, from: Voicing) -> Double {
        Double(rank) * 0.6
            + Double(abs(v.lowestFret - from.lowestFret)) * 0.8
            + Double(v.fingersToMove(from: from)) * 0.5
    }

    private static func score(_ frets: [Int?], tuning: Tuning, bass: Int,
                              required: Set<Int>, minSounding: Int) -> Double? {
        let sounding = frets.indices.filter { frets[$0] != nil }
        guard let first = sounding.first, let last = sounding.last else { return nil }
        // No muted strings in the middle of a shape.
        for i in first...last where frets[i] == nil { return nil }
        guard sounding.count >= minSounding else { return nil }

        let notes = sounding.map { tuning.notes[$0] + (frets[$0] ?? 0) }
        guard let lowest = notes.min(), NoteMath.pitchClass(lowest) == bass else { return nil }
        guard required.isSubset(of: Set(notes.map { NoteMath.pitchClass($0) })) else { return nil }

        let fretted = sounding.compactMap { frets[$0] }.filter { $0 > 0 }
        var low = 0, span = 0, fingers = 0
        if let minFret = fretted.min(), let maxFret = fretted.max() {
            low = minFret
            span = maxFret - minFret
            guard span <= 3 else { return nil }
            let atLowest = fretted.filter { $0 == minFret }.count
            let barre = atLowest > 1
            fingers = (barre ? 1 : atLowest) + fretted.filter { $0 > minFret }.count
            guard fingers <= 4 else { return nil }
            if barre, let barreStart = sounding.first(where: { frets[$0] == minFret }) {
                // A barre can't have an open string ringing underneath it.
                for i in barreStart..<frets.count where frets[i] == 0 { return nil }
            }
        }
        let opens = sounding.filter { frets[$0] == 0 }.count
        let mutes = frets.count - sounding.count
        var result = Double(low) + Double(span) * 1.2 + Double(fingers) * 0.6
            + Double(mutes) * 0.8 - Double(opens) * 0.4 - Double(sounding.count) * 0.2
        if low >= 4 && opens > 0 { result += 1.5 }
        return result
    }

    // MARK: Chord families

    struct FamilyMember: Identifiable {
        let chord: Chord
        let role: String
        let vibe: String
        var id: String { chord.name + role }
    }

    struct FamilySection: Identifiable {
        let title: String
        let members: [FamilyMember]
        var id: String { title }
    }

    struct Progression: Identifiable {
        let name: String
        let feel: String
        let chords: [Chord]
        var id: String { name }
    }

    struct Family {
        let keyName: String
        let sections: [FamilySection]
        let progressions: [Progression]
    }

    private typealias Degree = (offset: Int, suffix: String, role: String, vibe: String)

    private static let majorDegrees: [Degree] = [
        (0, "", "I", "Home: stable and resolved"),
        (2, "m", "ii", "Gentle movement, sets up V"),
        (4, "m", "iii", "Wistful, in-between"),
        (5, "", "IV", "Lift and warmth"),
        (7, "", "V", "Tension that pulls back home"),
        (9, "m", "vi", "The sad cousin (relative minor)"),
        (11, "dim", "vii°", "Tense passing chord")
    ]

    private static let minorDegrees: [Degree] = [
        (0, "m", "i", "Home, but dark"),
        (2, "dim", "ii°", "Uneasy, tense"),
        (3, "", "III", "Brighter relative major"),
        (5, "m", "iv", "Deep sadness"),
        (7, "m", "v", "Soft pull back home"),
        (8, "", "VI", "Epic, cinematic"),
        (10, "", "VII", "Heroic rock lift")
    ]

    static func family(of chord: Chord) -> Family {
        let kind = chord.quality.kind
        let isMinorKey = kind == .minor
        let key: Int
        switch kind {
        case .dominant: key = NoteMath.pitchClass(chord.root + 5)     // the chord is the V of this key
        case .diminished: key = NoteMath.pitchClass(chord.root + 1)   // the chord is the vii° of this key
        default: key = chord.root
        }
        let flats = isMinorKey ? [0, 2, 3, 5, 7, 8, 10].contains(key) : flatRoots.contains(key)

        func make(_ offset: Int, _ suffix: String) -> Chord? {
            guard let q = ChordLibrary.quality(suffix) else { return nil }
            return Chord(root: NoteMath.pitchClass(key + offset), quality: q, flats: flats)
        }

        let keyName = NoteMath.pcName(key, flats: flats) + (isMinorKey ? " minor" : " major")

        // 1. Other chords in the same key.
        let degrees = isMinorKey ? minorDegrees : majorDegrees
        let sameKey: [FamilyMember] = degrees.compactMap { d in
            guard let c = make(d.offset, d.suffix), c.root != chord.root else { return nil }
            return FamilyMember(chord: c, role: d.role, vibe: d.vibe)
        }

        // 2. Same root, different colour.
        let colourSuffixes: [String]
        switch kind {
        case .major, .augmented: colourSuffixes = ["maj7", "add9", "sus2", "sus4", "6", "7", ""]
        case .minor: colourSuffixes = ["m7", "madd9", "m9", "sus2", "sus4", "m6", "m"]
        case .dominant: colourSuffixes = ["", "9", "7sus4", "sus4", "7"]
        case .diminished: colourSuffixes = ["dim7", "m7b5", "m"]
        case .power, .suspended: colourSuffixes = ["", "m", "sus2", "sus4", "add9"]
        }
        let colours: [FamilyMember] = colourSuffixes.compactMap { suffix in
            guard suffix != chord.quality.suffix, let q = ChordLibrary.quality(suffix) else { return nil }
            let c = Chord(root: chord.root, quality: q, flats: chord.flats)
            return FamilyMember(chord: c, role: "Colour", vibe: q.vibe)
        }

        // 3. Borrowed chords for extra flavour.
        let borrowedList: [Degree] = isMinorKey
            ? [(7, "", "V", "Dramatic pull home"), (5, "", "IV", "Unexpected brightness (Dorian)")]
            : [(5, "m", "iv", "Bittersweet, borrowed from minor"),
               (10, "", "bVII", "Anthemic rock sound"),
               (8, "", "bVI", "Big and cinematic")]
        let borrowed: [FamilyMember] = borrowedList.compactMap { d in
            guard let c = make(d.offset, d.suffix) else { return nil }
            return FamilyMember(chord: c, role: d.role, vibe: d.vibe)
        }

        // Example progressions in this key.
        typealias Step = (Int, String)
        let recipes: [(String, String, [Step])] = isMinorKey
            ? [("i – VI – III – VII", "Epic, anthemic", [(0, "m"), (8, ""), (3, ""), (10, "")]),
               ("i – iv – v", "Classic, melancholic", [(0, "m"), (5, "m"), (7, "m")]),
               ("i – VII – VI – VII", "Driving rock", [(0, "m"), (10, ""), (8, ""), (10, "")]),
               ("i – iv – V", "Dramatic, resolves hard", [(0, "m"), (5, "m"), (7, "")])]
            : [("I – V – vi – IV", "Pop anthem", [(0, ""), (7, ""), (9, "m"), (5, "")]),
               ("I – IV – V", "Rock and blues", [(0, ""), (5, ""), (7, "")]),
               ("vi – IV – I – V", "Emotional, building", [(9, "m"), (5, ""), (0, ""), (7, "")]),
               ("ii – V – I", "Jazzy, smooth", [(2, "m7"), (7, "7"), (0, "maj7")])]
        let progressions = recipes.map { recipe in
            Progression(name: recipe.0, feel: recipe.1, chords: recipe.2.compactMap { make($0.0, $0.1) })
        }

        return Family(keyName: keyName,
                      sections: [
                        FamilySection(title: "Same key (\(keyName))", members: sameKey),
                        FamilySection(title: "Same root, different colour", members: colours),
                        FamilySection(title: "Borrowed flavours", members: borrowed)
                      ],
                      progressions: progressions)
    }
}
