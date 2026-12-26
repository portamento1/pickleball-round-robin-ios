import Foundation

/// Hard roster limits shared by the scheduler, parser helpers, and app UI.
public enum RosterCapacity {
    public static let minimumPlayers = RoundRobinScheduler.minPlayers
    public static let maximumPlayers = RoundRobinScheduler.maxPlayers
    public static let roundCount = RoundRobinScheduler.defaultRounds

    public static func spotsLeft(currentCount: Int) -> Int {
        max(0, maximumPlayers - currentCount)
    }

    public static func isAtCapacity(_ currentCount: Int) -> Bool {
        currentCount >= maximumPlayers
    }

    public static func canGenerate(playerCount: Int) -> Bool {
        playerCount >= minimumPlayers && playerCount <= maximumPlayers
    }

    public enum BulkAddStatus: Equatable, Sendable {
        case allowed
        case rosterFull
        case overflow(spotsLeft: Int, extraNames: Int)
    }

    /// `parsedCount` is the number of names remaining after cleanup and duplicate removal.
    public static func bulkAddStatus(currentCount: Int, parsedCount: Int) -> BulkAddStatus {
        let spots = spotsLeft(currentCount: currentCount)
        if spots == 0 { return .rosterFull }
        if parsedCount > spots {
            return .overflow(spotsLeft: spots, extraNames: parsedCount - spots)
        }
        return .allowed
    }

    public static func bulkAddMessage(currentCount: Int, parsedCount: Int) -> String? {
        switch bulkAddStatus(currentCount: currentCount, parsedCount: parsedCount) {
        case .allowed:
            return nil
        case .rosterFull:
            return "Maximum 40 players reached. Remove players before adding more."
        case .overflow(let spotsLeft, let extraNames):
            return "Maximum 40 players. \(spotsLeft) spots left; remove \(extraNames) names to add."
        }
    }

    public static func replaceLoadMessage(selectedCount: Int) -> String? {
        guard selectedCount > maximumPlayers else { return nil }
        return "Maximum 40 players. Deselect \(selectedCount - maximumPlayers) to continue."
    }

    /// Count after adding selected names that are not already on the current list.
    public static func addToCurrentCount(currentNames: [String], selectedNames: [String]) -> Int {
        var combined = currentNames
        for name in selectedNames where !PlayerNameParser.isDuplicate(name, among: combined) {
            combined.append(name)
        }
        return combined.count
    }

    public static func addToCurrentMessage(currentNames: [String], selectedNames: [String]) -> String? {
        let total = addToCurrentCount(currentNames: currentNames, selectedNames: selectedNames)
        guard total > maximumPlayers else { return nil }
        return "Maximum 40 players. Deselect \(total - maximumPlayers) to continue."
    }
}
