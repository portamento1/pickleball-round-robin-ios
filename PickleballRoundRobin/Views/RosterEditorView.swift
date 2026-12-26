import SwiftUI
import RoundRobinCore

struct RosterEditorView: View {
    let rosterID: UUID
    var currentPlayerNames: [String] = []
    var onUsePlayers: (([String], Bool) -> Void)? = nil
    var onFinished: (() -> Void)? = nil

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var selectedNames: Set<String> = []
    @State private var isEditing = false
    @State private var draftNames: [String] = []
    @State private var newMember = ""
    @State private var memberFeedback: String?
    @State private var showUsePrompt = false
    @State private var renameText = ""

    private var roster: SavedRoster? {
        store.savedRosters.first { $0.id == rosterID }
    }

    var body: some View {
        Group {
            if let roster {
                content(roster)
            } else {
                Text("Roster not found")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(roster?.name ?? "Roster")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isEditing ? "Done" : "Edit") {
                    if isEditing {
                        store.updateRosterMembers(id: rosterID, names: draftNames)
                        selectedNames = Set(draftNames)
                    } else {
                        draftNames = roster?.playerNames ?? []
                    }
                    isEditing.toggle()
                }
                .frame(minHeight: Theme.minTap)
            }
        }
        .onAppear {
            let names = roster?.playerNames ?? []
            draftNames = names
            selectedNames = Set(names)
            renameText = roster?.name ?? ""
        }
        .confirmationDialog("Use these players?", isPresented: $showUsePrompt, titleVisibility: .visible) {
            Button("Replace current list") {
                applyChosen(replace: true)
            }
            .disabled(replaceCapacityMessage != nil)
            Button("Add to current list") {
                applyChosen(replace: false)
            }
            .disabled(addCapacityMessage != nil)
            Button("Cancel", role: .cancel) {}
        }
        .safeAreaInset(edge: .bottom) {
            if !isEditing {
                Button {
                    usePlayers()
                } label: {
                    Text(useTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canUsePlayers)
                .padding(16)
                .background(.bar)
            }
        }
    }

    @ViewBuilder
    private func content(_ roster: SavedRoster) -> some View {
        List {
            if isEditing {
                Section("Roster name") {
                    TextField("Name", text: $renameText)
                        .onSubmit {
                            store.renameRoster(id: rosterID, to: renameText)
                        }
                }
                Section("Members") {
                    ForEach(draftNames, id: \.self) { name in
                        Text(name)
                    }
                    .onDelete { offsets in
                        draftNames.remove(atOffsets: offsets)
                    }
                    HStack {
                        TextField("Add member", text: $newMember)
                            .textInputAutocapitalization(.words)
                            .onSubmit(addMember)
                        Button("Add", action: addMember)
                            .disabled(PlayerNameParser.normalize(newMember).isEmpty)
                    }
                    if let memberFeedback {
                        Text(memberFeedback)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.red)
                    } else if RosterCapacity.isAtCapacity(draftNames.count) {
                        Text("Maximum 40 players reached")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                }
            } else {
                Section {
                    Text("Tap a name to mark someone absent for today. The saved roster stays unchanged.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let replaceCapacityMessage {
                        Text(replaceCapacityMessage)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                    if currentPlayerNames.isEmpty == false, let addCapacityMessage {
                        Text(addCapacityMessage)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                }
                Section("Players") {
                    ForEach(roster.playerNames, id: \.self) { name in
                        Button {
                            toggle(name)
                        } label: {
                            HStack {
                                Image(systemName: selectedNames.contains(name) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedNames.contains(name) ? Theme.courtGreen : .secondary)
                                    .font(.title3)
                                Text(name)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(selectedNames.contains(name) ? .primary : .secondary)
                                    .strikethrough(!selectedNames.contains(name))
                                Spacer()
                            }
                            .frame(minHeight: Theme.minTap)
                        }
                        .accessibilityLabel("\(name), \(selectedNames.contains(name) ? "playing today" : "absent")")
                    }
                }
            }
        }
    }

    private var chosenNames: [String] {
        (roster?.playerNames ?? []).filter { selectedNames.contains($0) }
    }

    private var useTitle: String {
        let n = chosenNames.count
        return n == 1 ? "Use 1 Player" : "Use \(n) Players"
    }

    private func toggle(_ name: String) {
        if selectedNames.contains(name) {
            selectedNames.remove(name)
        } else {
            selectedNames.insert(name)
        }
        Haptics.light()
    }

    private var replaceCapacityMessage: String? {
        RosterCapacity.replaceLoadMessage(selectedCount: chosenNames.count)
    }

    private var addCapacityMessage: String? {
        RosterCapacity.addToCurrentMessage(currentNames: currentPlayerNames, selectedNames: chosenNames)
    }

    private var canUsePlayers: Bool {
        guard !chosenNames.isEmpty else { return false }
        if currentPlayerNames.isEmpty {
            return replaceCapacityMessage == nil
        }
        return replaceCapacityMessage == nil || addCapacityMessage == nil
    }

    private func addMember() {
        if RosterCapacity.isAtCapacity(draftNames.count) {
            memberFeedback = "Maximum 40 players reached"
            Haptics.warning()
            return
        }
        let result = PlayerNameParser.validateSingleAdd(newMember, existing: draftNames)
        switch result {
        case .valid(let name):
            draftNames.append(name)
            newMember = ""
            memberFeedback = nil
        case .blank:
            break
        case .tooLong:
            memberFeedback = "Names can be at most 30 characters."
        case .duplicate(let existing):
            memberFeedback = "\(existing) is already on the list."
        }
    }

    private func usePlayers() {
        if store.players.isEmpty && onUsePlayers == nil {
            applyChosen(replace: true)
        } else {
            showUsePrompt = true
        }
    }

    private func applyChosen(replace: Bool) {
        if replace, replaceCapacityMessage != nil { return }
        if !replace, addCapacityMessage != nil { return }
        if let onUsePlayers {
            onUsePlayers(chosenNames, replace)
        } else if replace {
            store.replacePlayers(with: chosenNames)
        } else {
            store.addParsedNames(chosenNames)
        }
        if let onFinished {
            onFinished()
        } else {
            dismiss()
        }
    }
}
