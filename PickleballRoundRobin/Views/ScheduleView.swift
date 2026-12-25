import SwiftUI
import RoundRobinCore

struct ScheduleView: View {
    @Environment(AppStore.self) private var store
    @State private var showShare = false
    @State private var showEditPlayers = false
    @State private var confirmRegenerate = false
    @State private var confirmNewSession = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            VStack(spacing: 0) {
                Picker("View", selection: Binding(
                    get: { store.session.viewMode },
                    set: { store.setViewMode($0) }
                )) {
                    Text("By Round").tag(ScheduleViewMode.byRound)
                    Text("By Player").tag(ScheduleViewMode.byPlayer)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .accessibilityLabel("Schedule view mode")

                if store.session.viewMode == .byRound {
                    RoundScheduleView()
                } else {
                    PlayerScheduleView()
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showShare = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .frame(width: Theme.minTap, height: Theme.minTap)
                    }
                    .accessibilityLabel("Share")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Regenerate", systemImage: "arrow.clockwise") {
                            handleRegenerate()
                        }
                        Button("Edit Players", systemImage: "person.crop.circle") {
                            showEditPlayers = true
                        }
                        Button("New Session", systemImage: "plus.circle", role: .destructive) {
                            confirmNewSession = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .frame(width: Theme.minTap, height: Theme.minTap)
                    }
                    .accessibilityLabel("More")
                }
            }
            .sheet(isPresented: $showShare) {
                ShareScheduleSheet()
            }
            .sheet(isPresented: $showEditPlayers) {
                EditPlayersSheet()
            }
            .alert("Regenerate all 8 rounds?", isPresented: $confirmRegenerate) {
                Button("Regenerate", role: .destructive) {
                    Task { await store.performRegenerate(offerUndo: false) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Rounds already played will change.")
            }
            .confirmationDialog("Start a new session?", isPresented: $confirmNewSession, titleVisibility: .visible) {
                Button("New Session", role: .destructive) {
                    store.startNewSession()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The current schedule will be cleared. Your player list stays.")
            }
        }
    }

    private func handleRegenerate() {
        if store.session.currentRoundMarker >= 2 {
            confirmRegenerate = true
        } else {
            Task { await store.performRegenerate(offerUndo: true) }
        }
    }
}
