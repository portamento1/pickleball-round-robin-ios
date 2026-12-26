import Foundation

/// A player on the active roster. Identity is stable across schedule generation.
public struct Player: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String

    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

/// A doubles partnership.
public struct Team: Hashable, Codable, Sendable {
    public var player1: Player
    public var player2: Player

    public init(player1: Player, player2: Player) {
        self.player1 = player1
        self.player2 = player2
    }

    public var players: [Player] { [player1, player2] }

    public var displayName: String {
        "\(player1.name) & \(player2.name)"
    }
}

/// One doubles match on a numbered court.
public struct CourtMatch: Identifiable, Hashable, Codable, Sendable {
    /// 1-based court number.
    public var court: Int
    public var teamA: Team
    public var teamB: Team

    public var id: Int { court }

    public init(court: Int, teamA: Team, teamB: Team) {
        self.court = court
        self.teamA = teamA
        self.teamB = teamB
    }

    public var players: [Player] { teamA.players + teamB.players }
}

/// One round of simultaneous matches plus any byes.
public struct Round: Identifiable, Hashable, Codable, Sendable {
    /// 1-based round number.
    public var number: Int
    public var matches: [CourtMatch]
    public var byes: [Player]

    public var id: Int { number }

    public init(number: Int, matches: [CourtMatch], byes: [Player]) {
        self.number = number
        self.matches = matches
        self.byes = byes
    }
}

/// A generated 10-round schedule bound to a concrete player list.
public struct Schedule: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var players: [Player]
    public var rounds: [Round]
    public var seed: UInt64
    public var stats: RRScheduleStats
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        players: [Player],
        rounds: [Round],
        seed: UInt64,
        stats: RRScheduleStats,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.players = players
        self.rounds = rounds
        self.seed = seed
        self.stats = stats
        self.createdAt = createdAt
    }

    public var playerCount: Int { players.count }
    public var courtCount: Int { rounds.first?.matches.count ?? (players.count / 4) }
    public var byesPerRound: Int { players.count % 4 }
    public var roundCount: Int { rounds.count }

    public func round(number: Int) -> Round? {
        rounds.first { $0.number == number }
    }

    public func player(id: UUID) -> Player? {
        players.first { $0.id == id }
    }
}

/// A named, reusable list of player names.
public struct SavedRoster: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var playerNames: [String]
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        playerNames: [String],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.playerNames = playerNames
        self.updatedAt = updatedAt
    }
}

/// How the generated schedule is browsed on court.
public enum ScheduleViewMode: String, Codable, Sendable, CaseIterable, Hashable {
    case byRound
    case byPlayer
}

/// Persisted in-progress session, restored on relaunch.
public struct SessionState: Hashable, Codable, Sendable {
    public var players: [Player]
    public var schedule: Schedule?
    public var viewMode: ScheduleViewMode
    public var selectedRound: Int
    public var currentRoundMarker: Int

    public init(
        players: [Player] = [],
        schedule: Schedule? = nil,
        viewMode: ScheduleViewMode = .byRound,
        selectedRound: Int = 1,
        currentRoundMarker: Int = 1
    ) {
        self.players = players
        self.schedule = schedule
        self.viewMode = viewMode
        self.selectedRound = selectedRound
        self.currentRoundMarker = currentRoundMarker
    }

    public static let empty = SessionState()

    public var playerCount: Int { players.count }
    public var courtCount: Int { players.count / 4 }
    public var byesPerRound: Int { players.count % 4 }
}

/// Errors produced by `ScheduleService`.
public enum ScheduleServiceError: Error, Equatable, LocalizedError, Sendable {
    case insufficientPlayers(minimum: Int, actual: Int)
    case tooManyPlayers(maximum: Int, actual: Int)

    public var errorDescription: String? {
        switch self {
        case .insufficientPlayers(let minimum, let actual):
            return "At least \(minimum) players are required to generate a schedule (got \(actual))."
        case .tooManyPlayers(let maximum, let actual):
            return "A schedule can have at most \(maximum) players (got \(actual))."
        }
    }
}
