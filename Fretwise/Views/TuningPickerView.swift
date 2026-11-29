import SwiftUI

/// A full-screen list of tunings that scrolls, with a way to make your own.
struct TuningPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var tunings: TuningStore
    @State private var editing: Tuning?

    private var guitar: [Tuning] { Tuning.builtIn.filter { !$0.isBass } }
    private var bass: [Tuning] { Tuning.builtIn.filter { $0.isBass } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        editing = Tuning(id: UUID().uuidString, name: "",
                                         notes: tunings.selected.notes, isCustom: true)
                    } label: {
                        Label("New custom tuning", systemImage: "plus.circle.fill")
                    }
                } footer: {
                    Text("Starts from the tuning you have selected now.")
                }

                if !tunings.custom.isEmpty {
                    Section("My tunings") {
                        ForEach(tunings.custom) { tuning in
                            row(tuning)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        tunings.delete(tuning)
                                    } label: { Label("Delete", systemImage: "trash") }
                                    Button { editing = tuning } label: {
                                        Label("Edit", systemImage: "pencil")
                                    }
                                    .tint(.orange)
                                }
                        }
                    }
                }

                Section("Guitar") {
                    ForEach(guitar) { row($0) }
                }
                Section("Bass") {
                    ForEach(bass) { row($0) }
                }
            }
            .navigationTitle("Choose tuning")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $editing) { tuning in
                TuningEditorView(draft: tuning)
            }
            .onChange(of: tunings.selectedID) { dismiss() }
        }
    }

    private func row(_ tuning: Tuning) -> some View {
        Button {
            tunings.selectedID = tuning.id
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tuning.name).foregroundStyle(.primary)
                    Text(tuning.shortName)
                        .font(.subheadline.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if tunings.selectedID == tuning.id {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }
        }
    }
}
