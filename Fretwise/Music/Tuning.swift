import Foundation

/// A tuning, stored low string first as MIDI note numbers.
struct Tuning: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var notes: [Int]
    var isCustom: Bool = false

    var stringCount: Int { notes.count }

    /// Built-in bass tunings have four strings and sit low.
    var isBass: Bool { notes.count == 4 }

    /// "D A D G B E"
    var shortName: String {
        notes.map { NoteMath.pcName($0) }.joined(separator: " ")
    }

    /// Guitar strings are numbered from the thinnest (1) to the thickest (6).
    func stringNumber(index: Int) -> Int { stringCount - index }

    static let standard = Tuning(id: "Standard", name: "Standard", notes: [40, 45, 50, 55, 59, 64])

    static let builtIn: [Tuning] = [
        standard,
        Tuning(id: "Drop D", name: "Drop D", notes: [38, 45, 50, 55, 59, 64]),
        Tuning(id: "Half step down", name: "Half step down (Eb)", notes: [39, 44, 49, 54, 58, 63]),
        Tuning(id: "Whole step down", name: "Whole step down (D)", notes: [38, 43, 48, 53, 57, 62]),
        Tuning(id: "Drop C#", name: "Drop C#", notes: [37, 44, 49, 54, 58, 63]),
        Tuning(id: "Drop C", name: "Drop C", notes: [36, 43, 48, 53, 57, 62]),
        Tuning(id: "B standard", name: "B Standard (down 5)", notes: [35, 40, 45, 50, 54, 59]),
        Tuning(id: "Drop B", name: "Drop B", notes: [35, 42, 47, 52, 56, 61]),
        Tuning(id: "A standard", name: "A Standard (down 7)", notes: [33, 38, 43, 48, 52, 57]),
        Tuning(id: "Drop A", name: "Drop A", notes: [33, 40, 45, 50, 54, 59]),
        Tuning(id: "DADGAD", name: "DADGAD", notes: [38, 45, 50, 55, 57, 62]),
        Tuning(id: "Open G", name: "Open G", notes: [38, 43, 50, 55, 59, 62]),
        Tuning(id: "Open D", name: "Open D", notes: [38, 45, 50, 54, 57, 62]),
        Tuning(id: "Open E", name: "Open E", notes: [40, 47, 52, 56, 59, 64]),
        Tuning(id: "Open C", name: "Open C", notes: [36, 43, 48, 55, 60, 64]),
        Tuning(id: "Bass standard", name: "Bass: Standard", notes: [28, 33, 38, 43]),
        Tuning(id: "Bass drop D", name: "Bass: Drop D", notes: [26, 33, 38, 43])
    ]
}

/// Keeps the built-in and your own tunings, and remembers which one is selected.
final class TuningStore: ObservableObject {
    @Published var custom: [Tuning] = [] { didSet { save() } }
    @Published var selectedID: String = Tuning.standard.id {
        didSet { UserDefaults.standard.set(selectedID, forKey: Keys.selected) }
    }

    private enum Keys {
        static let custom = "customTunings"
        static let selected = "selectedTuning"
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Keys.custom),
           let saved = try? JSONDecoder().decode([Tuning].self, from: data) {
            custom = saved
        }
        if let id = UserDefaults.standard.string(forKey: Keys.selected) {
            selectedID = id
        }
    }

    var all: [Tuning] { Tuning.builtIn + custom }

    var selected: Tuning { tuning(id: selectedID) ?? Tuning.standard }

    func tuning(id: String) -> Tuning? { all.first { $0.id == id } }

    func addOrUpdate(_ tuning: Tuning) {
        if let index = custom.firstIndex(where: { $0.id == tuning.id }) {
            custom[index] = tuning
        } else {
            custom.append(tuning)
        }
    }

    func delete(_ tuning: Tuning) {
        custom.removeAll { $0.id == tuning.id }
        if selectedID == tuning.id { selectedID = Tuning.standard.id }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(custom) {
            UserDefaults.standard.set(data, forKey: Keys.custom)
        }
    }
}
