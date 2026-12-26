import Foundation
import Observation
import RoundRobinCore

@Observable
@MainActor
final class AppStore {
    var session: SessionState
    var savedRosters: [SavedRoster]
    var isGenerating = false
    var showGeneratingOverlay = false
    var toast: ToastMessage?
    var lastError: String?
    var showTooManyPlayersAlert = false

    private let persistence: LocalPersistence
    private var toastClearTask: Task<Void, Never>?
    private var overlayTask: Task<Void, Never>?
    private var pendingDeletedPlayer: (player: Player, index: Int)?
    private var pendingRegenerateUndo: Schedule?

    init(persistence: LocalPersistence = LocalPersistence()) {
        self.persistence = persistence
        if let restored = try? persistence.loadSession() {
            self.session = restored
        } else {
            self.session = .empty
        }
        self.savedRosters = (try? persistence.loadRosters()) ?? []
        clampRoundPointers()
    }

    var players: [Player] { session.players }
    var schedule: Schedule? { session.schedule }
    var playerNames: [String] { session.players.map(\.name) }
    var canGenerate: Bool { RosterCapacity.canGenerate(playerCount: session.players.count) }
    var playersNeeded: Int { max(0, ScheduleService.minimumPlayers - session.players.count) }
    var isAtPlayerCap: Bool { RosterCapacity.isAtCapacity(session.players.count) }

    // MARK: - Players

    @discardableResult
    func addPlayer(rawName: String) -> PlayerNameValidation {
        let result = PlayerNameParser.validateSingleAdd(rawName, existing: playerNames)
        if case .valid(let name) = result {
            guard !isAtPlayerCap else { return result }
            session.players.append(Player(name: name))
            persistSession()
        }
        return result
    }

    @discardableResult
    func renamePlayer(id: UUID, rawName: String) -> PlayerNameValidation {
        guard let index = session.players.firstIndex(where: { $0.id == id }) else {
            return .blank
        }
        let current = session.players[index].name
        let result = PlayerNameParser.validateSingleAdd(rawName, existing: playerNames, excluding: current)
        if case .valid(let name) = result {
            session.players[index].name = name
            if var schedule = session.schedule {
                schedule.players = session.players
                session.schedule = schedule
            }
            persistSession()
        }
        return result
    }

    func deletePlayer(id: UUID) {
        guard let index = session.players.firstIndex(where: { $0.id == id }) else { return }
        let removed = session.players.remove(at: index)
        pendingDeletedPlayer = (removed, index)
        persistSession()
        presentToast(ToastMessage(text: "Removed \(removed.name)", undoTitle: "Undo"), duration: 5) { [weak self] in
            self?.undoDelete()
        }
    }

    func undoDelete() {
        guard let pending = pendingDeletedPlayer else { return }
        let index = min(pending.index, session.players.count)
        session.players.insert(pending.player, at: index)
        pendingDeletedPlayer = nil
        persistSession()
        clearToast()
    }

    func addParsedNames(_ names: [String]) {
        guard RosterCapacity.bulkAddStatus(currentCount: session.players.count, parsedCount: names.count) == .allowed else {
            return
        }
        for name in names {
            if case .valid(let clean) = PlayerNameParser.validateSingleAdd(name, existing: playerNames) {
                guard session.players.count < RosterCapacity.maximumPlayers else { break }
                session.players.append(Player(name: clean))
            }
        }
        persistSession()
    }

    func replacePlayers(with names: [String]) {
        guard names.count <= RosterCapacity.maximumPlayers else { return }
        session.players = names.map { Player(name: $0) }
        persistSession()
    }

    func applyEditedPlayers(_ players: [Player]) async {
        session.players = players
        persistSession()
        await generateSchedule(resetMarker: true)
    }

    // MARK: - Schedule

    func generateSchedule(resetMarker: Bool = true) async {
        if session.players.count > RosterCapacity.maximumPlayers {
            session.schedule = nil
            persistSession()
            showTooManyPlayersAlert = true
            return
        }
        guard canGenerate else { return }
        isGenerating = true
        lastError = nil
        overlayTask?.cancel()
        overlayTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.showGeneratingOverlay = true
        }

        let snapshot = session.players
        do {
            let generated = try await Task.detached(priority: .userInitiated) {
                try ScheduleService().generate(players: snapshot)
            }.value
            overlayTask?.cancel()
            session.schedule = generated
            session.viewMode = .byRound
            if resetMarker {
                session.selectedRound = 1
                session.currentRoundMarker = 1
            } else {
                clampRoundPointers()
            }
            persistSession()
            Haptics.success()
        } catch let error as ScheduleServiceError {
            overlayTask?.cancel()
            lastError = error.localizedDescription
            if case .tooManyPlayers = error {
                session.schedule = nil
                persistSession()
                showTooManyPlayersAlert = true
            } else {
                presentToast(ToastMessage(text: error.localizedDescription), duration: 4)
            }
        } catch {
            overlayTask?.cancel()
            lastError = error.localizedDescription
            presentToast(ToastMessage(text: error.localizedDescription), duration: 4)
        }

        isGenerating = false
        showGeneratingOverlay = false
    }

    func regenerate(confirmIfNeeded: Bool) async -> Bool {
        if confirmIfNeeded && session.currentRoundMarker >= 2 {
            return false
        }
        await performRegenerate(offerUndo: session.currentRoundMarker <= 1)
        return true
    }

    func performRegenerate(offerUndo: Bool) async {
        let previous = session.schedule
        await generateSchedule(resetMarker: true)
        if offerUndo, previous != nil, session.schedule != nil {
            pendingRegenerateUndo = previous
            presentToast(ToastMessage(text: "Schedule regenerated", undoTitle: "Undo"), duration: 5) { [weak self] in
                self?.undoRegenerate()
            }
        }
    }

    func undoRegenerate() {
        guard let previous = pendingRegenerateUndo else { return }
        session.schedule = previous
        session.selectedRound = 1
        session.currentRoundMarker = 1
        pendingRegenerateUndo = nil
        persistSession()
        clearToast()
    }

    func setViewMode(_ mode: ScheduleViewMode) {
        session.viewMode = mode
        persistSession()
    }

    func selectRound(_ number: Int) {
        session.selectedRound = min(max(number, 1), RosterCapacity.roundCount)
        persistSession()
    }

    func goToPreviousRound() {
        selectRound(session.selectedRound - 1)
    }

    func goToNextRound() {
        let next = min(session.selectedRound + 1, RosterCapacity.roundCount)
        session.selectedRound = next
        session.currentRoundMarker = max(session.currentRoundMarker, next)
        persistSession()
        Haptics.light()
    }

    func markDone() {
        session.currentRoundMarker = RosterCapacity.roundCount
        persistSession()
        Haptics.success()
    }

    func jumpToRoundFromPlayerView(_ number: Int) {
        session.viewMode = .byRound
        session.selectedRound = min(max(number, 1), RosterCapacity.roundCount)
        persistSession()
    }

    func startNewSession() {
        session.schedule = nil
        session.viewMode = .byRound
        session.selectedRound = 1
        session.currentRoundMarker = 1
        persistSession()
    }

    func editPlayersFromSchedule() {
        session.schedule = nil
        persistSession()
    }

    // MARK: - Rosters

    func defaultRosterName(now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return "Roster \(formatter.string(from: now))"
    }

    func saveCurrentListAsRoster(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let rosterName = trimmed.isEmpty ? defaultRosterName() : trimmed
        let roster = SavedRoster(name: rosterName, playerNames: playerNames)
        savedRosters.insert(roster, at: 0)
        persistRosters()
        presentToast(ToastMessage(text: "Saved \(rosterName)"), duration: 3)
    }

    func renameRoster(id: UUID, to name: String) {
        guard let index = savedRosters.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        savedRosters[index].name = trimmed
        savedRosters[index].updatedAt = Date()
        persistRosters()
    }

    func deleteRoster(id: UUID) {
        savedRosters.removeAll { $0.id == id }
        persistRosters()
    }

    func updateRosterMembers(id: UUID, names: [String]) {
        guard let index = savedRosters.firstIndex(where: { $0.id == id }) else { return }
        savedRosters[index].playerNames = names
        savedRosters[index].updatedAt = Date()
        persistRosters()
    }

    // MARK: - Persistence / toast

    func persistSession() {
        clampRoundPointers()
        try? persistence.saveSession(session)
    }

    func persistRosters() {
        try? persistence.saveRosters(savedRosters)
    }

    func presentToast(_ message: ToastMessage, duration: TimeInterval, undo: (() -> Void)? = nil) {
        toastClearTask?.cancel()
        toast = message
        pendingUndoAction = undo
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.clearToast()
        }
    }

    func performToastUndo() {
        pendingUndoAction?()
    }

    func clearToast() {
        toastClearTask?.cancel()
        toast = nil
        pendingUndoAction = nil
    }

    private var pendingUndoAction: (() -> Void)?

    private func clampRoundPointers() {
        session.selectedRound = min(max(session.selectedRound, 1), RosterCapacity.roundCount)
        session.currentRoundMarker = min(max(session.currentRoundMarker, 1), RosterCapacity.roundCount)
    }
}
