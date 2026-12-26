import SwiftUI
import RoundRobinCore

struct EditPlayersSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draft: [Player] = []
    @State private var showPaste = false
    @State private var showRosters = false
    @State private var confirmApply = false

    var body: some View {
        NavigationStack {
            List {
                PlayerRosterEditor(
                    players: $draft,
                    showsRostersButton: true,
                    onPersist: {},
                    onOpenPaste: { showPaste = true },
                    onOpenRosters: { showRosters = true }
                )
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                ForEach(Array(draft.enumerated()), id: \.element.id) { index, player in
                    PlayerRosterRow(
                        index: index,
                        player: player,
                        players: $draft,
                        onPersist: {},
                        onDelete: { removed in
                            draft.removeAll { $0.id == removed.id }
                        }
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("Delete", role: .destructive) {
                            draft.removeAll { $0.id == player.id }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Edit Players")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { confirmApply = true }
                        .disabled(!canApply)
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                draft = store.players
            }
            .sheet(isPresented: $showPaste) {
                BulkPasteSheet(existingNames: draft.map(\.name)) { names in
                    guard RosterCapacity.bulkAddStatus(currentCount: draft.count, parsedCount: names.count) == .allowed else {
                        return
                    }
                    for name in names {
                        if case .valid(let clean) = PlayerNameParser.validateSingleAdd(name, existing: draft.map(\.name)) {
                            draft.append(Player(name: clean))
                        }
                    }
                }
            }
            .sheet(isPresented: $showRosters) {
                SavedRostersSheet(currentPlayerNames: draft.map(\.name)) { names, replace in
                    if replace {
                        draft = names.map { Player(name: $0) }
                    } else {
                        for name in names {
                            if case .valid(let clean) = PlayerNameParser.validateSingleAdd(name, existing: draft.map(\.name)) {
                                draft.append(Player(name: clean))
                            }
                        }
                    }
                }
            }
            .alert("A new 10-round schedule will be created for the updated player list.", isPresented: $confirmApply) {
                Button("Apply", role: .destructive) {
                    Task {
                        await store.applyEditedPlayers(draft)
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(changeSummary)
            }
        }
    }

    private var canApply: Bool {
        RosterCapacity.canGenerate(playerCount: draft.count) && draft != store.players
    }

    private var changeSummary: String {
        let oldNames = Set(store.players.map(\.id))
        let newNames = Set(draft.map(\.id))
        let added = draft.filter { !oldNames.contains($0.id) }.map(\.name)
        let removed = store.players.filter { !newNames.contains($0.id) }.map(\.name)
        let renamed = draft.compactMap { player -> String? in
            guard let original = store.players.first(where: { $0.id == player.id }), original.name != player.name else {
                return nil
            }
            return "\(original.name) → \(player.name)"
        }

        var parts: [String] = []
        if !added.isEmpty { parts.append("Added: \(added.joined(separator: ", "))") }
        if !removed.isEmpty { parts.append("Removed: \(removed.joined(separator: ", "))") }
        if !renamed.isEmpty { parts.append("Renamed: \(renamed.joined(separator: ", "))") }
        parts.append("A new 10-round schedule will be created for the updated player list.")
        return parts.joined(separator: " ")
    }
}
