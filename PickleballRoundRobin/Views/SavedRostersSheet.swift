import SwiftUI
import RoundRobinCore

struct SavedRostersSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var currentPlayerNames: [String]? = nil
    var onUsePlayers: (([String], Bool) -> Void)? = nil

    @State private var rosterPendingDelete: SavedRoster?
    @State private var rosterToRename: SavedRoster?
    @State private var renameText = ""
    @State private var saveName = ""
    @State private var showSavePrompt = false
    @State private var selectedRoster: SavedRoster?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        saveName = store.defaultRosterName()
                        showSavePrompt = true
                    } label: {
                        Label("Save Current List as Roster", systemImage: "square.and.arrow.down")
                            .frame(minHeight: Theme.minTap)
                    }
                    .disabled(store.players.isEmpty)
                }

                Section("Saved Rosters") {
                    if store.savedRosters.isEmpty {
                        Text("No saved rosters yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.savedRosters) { roster in
                            Button {
                                selectedRoster = roster
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(roster.name)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(Copy.players(roster.playerNames.count))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(minHeight: Theme.minTap)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button("Delete", role: .destructive) {
                                    rosterPendingDelete = roster
                                }
                                Button("Rename") {
                                    rosterToRename = roster
                                    renameText = roster.name
                                }
                                .tint(.blue)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Rosters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .navigationDestination(item: $selectedRoster) { roster in
                RosterEditorView(
                    rosterID: roster.id,
                    currentPlayerNames: currentPlayerNames ?? store.playerNames,
                    onUsePlayers: onUsePlayers
                ) {
                    dismiss()
                }
            }
            .alert("Save Roster", isPresented: $showSavePrompt) {
                TextField("Roster name", text: $saveName)
                Button("Save") {
                    store.saveCurrentListAsRoster(name: saveName)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Save the current player list for later.")
            }
            .alert("Rename Roster", isPresented: Binding(
                get: { rosterToRename != nil },
                set: { if !$0 { rosterToRename = nil } }
            )) {
                TextField("Roster name", text: $renameText)
                Button("Save") {
                    if let rosterToRename {
                        store.renameRoster(id: rosterToRename.id, to: renameText)
                    }
                    rosterToRename = nil
                }
                Button("Cancel", role: .cancel) { rosterToRename = nil }
            }
            .confirmationDialog(
                "Delete this roster?",
                isPresented: Binding(
                    get: { rosterPendingDelete != nil },
                    set: { if !$0 { rosterPendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let rosterPendingDelete {
                        store.deleteRoster(id: rosterPendingDelete.id)
                    }
                    rosterPendingDelete = nil
                }
                Button("Cancel", role: .cancel) { rosterPendingDelete = nil }
            }
        }
    }
}
