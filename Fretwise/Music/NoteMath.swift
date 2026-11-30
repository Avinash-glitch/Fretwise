import Foundation

/// Note names, MIDI numbers and frequencies.
/// MIDI 69 = A4 = 440 Hz. Low E on a guitar (E2) = MIDI 40.
enum NoteMath {
    static let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    static let flatNames  = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

    static func frequency(midi: Double, a4: Double = 440) -> Double {
        a4 * pow(2, (midi - 69) / 12)
    }

    static func midi(frequency: Double, a4: Double = 440) -> Double {
        69 + 12 * log2(frequency / a4)
    }

    static func pitchClass(_ midi: Int) -> Int {
        ((midi % 12) + 12) % 12
    }

    static func pcName(_ pc: Int, flats: Bool = false) -> String {
        (flats ? flatNames : sharpNames)[pitchClass(pc)]
    }

    /// "E2", "C#3"
    static func name(midi: Int, flats: Bool = false) -> String {
        let octave = Int(floor(Double(midi) / 12)) - 1
        return pcName(midi, flats: flats) + "\(octave)"
    }

    /// Reads a note letter plus optional sharp/flat from the start of a string.
    /// Returns the pitch class (0 = C) and how many characters were used.
    static func parsePitchClassPrefix(_ text: Substring) -> (pc: Int, length: Int)? {
        guard let first = text.first else { return nil }
        let letters: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        guard let upper = first.uppercased().first, let base = letters[upper] else { return nil }
        var pc = base
        var length = 1
        let rest = text.dropFirst()
        if let acc = rest.first {
            if acc == "#" || acc == "♯" { pc += 1; length = 2 }
            else if acc == "b" || acc == "♭" { pc -= 1; length = 2 }
        }
        return (pitchClass(pc), length)
    }

    /// Parses "E2", "Bb1", "f#3" into a MIDI number.
    static func parseNote(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let parsed = parsePitchClassPrefix(Substring(trimmed)),
              let octave = Int(trimmed.dropFirst(parsed.length)) else { return nil }
        return (octave + 1) * 12 + parsed.pc
    }

    /// Splits "EBEF#DE", "E B E F# D E" or "E flat B" into ["E", "B", "E", "F#", "D", "E"].
    /// Every letter A to G is a note, so a plain B is the note B. For a flat, write ♭ or the word
    /// "flat" (E♭, E flat). A number after a note fixes its octave ("E2").
    static func tokenizeNotes(_ text: String) -> [String] {
        let lower = text.lowercased()
        var tokens: [String] = []

        func addAccidental(_ mark: String) {
            guard let last = tokens.popLast(), let letter = last.first else { return }
            tokens.append(String(letter) + mark + last.dropFirst())
        }

        var index = lower.startIndex
        while index < lower.endIndex {
            let rest = lower[index...]
            let ch = lower[index]
            if rest.hasPrefix("sharp") {
                addAccidental("#")
                index = lower.index(index, offsetBy: 5)
                continue
            }
            if rest.hasPrefix("flat") {
                addAccidental("b")
                index = lower.index(index, offsetBy: 4)
                continue
            }
            if ch == "#" || ch == "♯" {
                addAccidental("#")
            } else if ch == "♭" {
                addAccidental("b")
            } else if "abcdefg".contains(ch) {
                tokens.append(String(ch).uppercased())
            } else if ("0"..."9").contains(ch), let last = tokens.popLast() {
                tokens.append(last + String(ch))
            }
            index = lower.index(after: index)
        }
        return tokens
    }
}
