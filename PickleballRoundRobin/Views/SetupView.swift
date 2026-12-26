import SwiftUI
import RoundRobinCore

struct SetupView: View {
    @Environment(AppStore.self) private var store
    @State private var showPaste = false
    @State private var showRosters = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                PlayerRosterEditor(
                    players: $store.session.players,
                    showsRostersButton: false,
                    onPersist: { store.persistSession() },
                    onOpenPaste: { showPaste = true },
                    onOpenRosters: { showRosters = true }
                )
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                ForEach(Array(store.session.players.enumerated()), id: \.element.id) { index, player in
                    PlayerRosterRow(
                        index: index,
                        player: player,
                        players: $store.session.players,
                        onPersist: { store.persistSession() },
                        onDelete: { store.deletePlayer(id: $0.id) }
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("Delete", role: .destructive) {
                            store.deletePlayer(id: player.id)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Round Robin")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showRosters = true
                    } label: {
                        Image(systemName: "person.2")
                            .frame(width: Theme.minTap, height: Theme.minTap)
                    }
                    .accessibilityLabel("Rosters")
                }
            }
            .safeAreaInset(edge: .bottom) {
                generateBar
            }
            .sheet(isPresented: $showPaste) {
                BulkPasteSheet(existingNames: store.playerNames) { names in
                    store.addParsedNames(names)
                }
            }
            .sheet(isPresented: $showRosters) {
                SavedRostersSheet()
            }
        }
    }

    private var generateBar: some View {
        VStack(spacing: 8) {
            if store.playersNeeded > 0 {
                Text(store.playersNeeded == 1 ? "Add 1 more player" : "Add \(store.playersNeeded) more players")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Button {
                Task { await store.generateSchedule() }
            } label: {
                Text("Generate 10-Round Schedule")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!store.canGenerate || store.isGenerating)
            .accessibilityHint(store.canGenerate ? "Creates a 10-round doubles schedule" : "Add more players first")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.bar)
    }
}
