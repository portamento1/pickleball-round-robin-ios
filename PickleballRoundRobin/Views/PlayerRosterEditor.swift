import SwiftUI
import RoundRobinCore

/// Shared add / paste / summary controls used by Setup and Edit Players.
struct PlayerRosterEditor: View {
    @Binding var players: [Player]
    var showsRostersButton: Bool = true
    var onPersist: () -> Void
    var onOpenPaste: () -> Void
    var onOpenRosters: () -> Void

    @State private var draft = ""
    @State private var feedback: String?
    @FocusState private var addFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            addRow
            if let feedback {
                Text(feedback)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.red)
                    .accessibilityLabel(feedback)
            } else if RosterCapacity.isAtCapacity(players.count) {
                Text("Maximum 40 players reached")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.red)
                    .accessibilityLabel("Maximum 40 players reached")
            }
            characterLimit
            pasteAndSummary
            if players.isEmpty {
                Text("Add at least 4 players to generate a schedule.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }
        }
    }

    private var addRow: some View {
        HStack(spacing: 10) {
            TextField("Player name", text: $draft)
                .textInputAutocapitalization(.words)
                .submitLabel(.next)
                .focused($addFieldFocused)
                .padding(.horizontal, 12)
                .frame(minHeight: Theme.minTap)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onSubmit(addCurrentDraft)
                .onChange(of: draft) { _, newValue in
                    if newValue.count > PlayerNameParser.maxNameLength {
                        draft = String(newValue.prefix(PlayerNameParser.maxNameLength))
                    }
                    if !RosterCapacity.isAtCapacity(players.count) {
                        feedback = nil
                    }
                }
                .onChange(of: players.count) { _, count in
                    if !RosterCapacity.isAtCapacity(count), feedback == "Maximum 40 players reached" {
                        feedback = nil
                    }
                }
                .accessibilityLabel("Player name")

            Button("Add", action: addCurrentDraft)
                .buttonStyle(.borderedProminent)
                .frame(minWidth: 72, minHeight: Theme.minTap)
                .disabled(PlayerNameParser.normalize(draft).isEmpty)
        }
    }

    private var characterLimit: some View {
        HStack {
            Spacer()
            Text("\(draft.count)/\(PlayerNameParser.maxNameLength)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(draft.count >= PlayerNameParser.maxNameLength ? Color.orange : Color.secondary)
                .accessibilityLabel("\(draft.count) of \(PlayerNameParser.maxNameLength) characters")
        }
    }

    private var pasteAndSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    onOpenPaste()
                } label: {
                    Label("Paste List", systemImage: "doc.on.clipboard")
                        .frame(maxWidth: .infinity, minHeight: Theme.minTap)
                }
                .buttonStyle(.bordered)

                if showsRostersButton {
                    Button {
                        onOpenRosters()
                    } label: {
                        Label("Rosters", systemImage: "person.2")
                            .frame(maxWidth: .infinity, minHeight: Theme.minTap)
                    }
                    .buttonStyle(.bordered)
                }
            }

            Text(Copy.summary(players: players.count))
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.courtGreen.opacity(0.14), in: Capsule())
                .accessibilityLabel(Copy.summary(players: players.count))
        }
    }

    private func addCurrentDraft() {
        if RosterCapacity.isAtCapacity(players.count) {
            feedback = "Maximum 40 players reached"
            Haptics.warning()
            return
        }
        let result = PlayerNameParser.validateSingleAdd(draft, existing: players.map(\.name))
        switch result {
        case .valid(let name):
            players.append(Player(name: name))
            draft = ""
            feedback = RosterCapacity.isAtCapacity(players.count) ? "Maximum 40 players reached" : nil
            addFieldFocused = true
            onPersist()
            Haptics.light()
        case .blank:
            feedback = nil
        case .tooLong:
            feedback = "Names can be at most \(PlayerNameParser.maxNameLength) characters."
        case .duplicate(let existing):
            feedback = "\(existing) is already on the list."
            Haptics.warning()
        }
    }
}

struct PlayerRosterRow: View {
    let index: Int
    let player: Player
    @Binding var players: [Player]
    var onPersist: () -> Void
    var onDelete: (Player) -> Void

    @State private var isEditing = false
    @State private var editDraft = ""
    @State private var editFeedback: String?
    @FocusState private var editFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Text("\(index + 1)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 28, alignment: .trailing)

                if isEditing {
                    TextField("Name", text: $editDraft)
                        .textInputAutocapitalization(.words)
                        .focused($editFieldFocused)
                        .onSubmit(commitEdit)
                        .onChange(of: editDraft) { _, newValue in
                            if newValue.count > PlayerNameParser.maxNameLength {
                                editDraft = String(newValue.prefix(PlayerNameParser.maxNameLength))
                            }
                        }
                    Button("Save", action: commitEdit)
                        .frame(minHeight: Theme.minTap)
                } else {
                    Button(action: beginEdit) {
                        Text(player.name)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: Theme.minTap)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Player \(index + 1), \(player.name)")
                    .accessibilityHint("Double tap to edit")
                }

                Button(role: .destructive) {
                    onDelete(player)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.title3)
                        .frame(width: Theme.minTap, height: Theme.minTap)
                }
                .accessibilityLabel("Remove \(player.name)")
            }

            if isEditing, let editFeedback {
                Text(editFeedback)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.red)
                    .padding(.leading, 40)
            }
        }
        .padding(.vertical, 2)
    }

    private func beginEdit() {
        isEditing = true
        editDraft = player.name
        editFeedback = nil
        editFieldFocused = true
    }

    private func commitEdit() {
        guard let idx = players.firstIndex(where: { $0.id == player.id }) else { return }
        let result = PlayerNameParser.validateSingleAdd(
            editDraft,
            existing: players.map(\.name),
            excluding: player.name
        )
        switch result {
        case .valid(let name):
            players[idx].name = name
            isEditing = false
            editFeedback = nil
            onPersist()
        case .blank:
            editFeedback = "Name cannot be blank."
        case .tooLong:
            editFeedback = "Names can be at most \(PlayerNameParser.maxNameLength) characters."
        case .duplicate(let existing):
            editFeedback = "\(existing) is already on the list."
        }
    }
}
