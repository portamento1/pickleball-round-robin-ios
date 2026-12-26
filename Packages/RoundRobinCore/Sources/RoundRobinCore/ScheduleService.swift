import Foundation

/// Maps named players onto `RoundRobinScheduler` and back to UUID-backed models.
public struct ScheduleService: Sendable {
    public static let roundCount = RoundRobinScheduler.defaultRounds
    public static let minimumPlayers = RoundRobinScheduler.minPlayers
    public static let maximumPlayers = RoundRobinScheduler.maxPlayers

    public init() {}

    /// Generates a 10-round doubles schedule using every available court (`N / 4`).
    /// When `seed` is `nil`, a fresh random seed is chosen so Regenerate yields a new draw.
    public func generate(players: [Player], seed: UInt64? = nil) throws -> Schedule {
        let n = players.count
        guard n >= Self.minimumPlayers else {
            throw ScheduleServiceError.insufficientPlayers(minimum: Self.minimumPlayers, actual: n)
        }
        guard n <= Self.maximumPlayers else {
            throw ScheduleServiceError.tooManyPlayers(maximum: Self.maximumPlayers, actual: n)
        }

        let resolvedSeed = seed ?? UInt64.random(in: UInt64.min...UInt64.max)
        var options = RRSchedulerOptions()
        options.seed = resolvedSeed

        let courts = n / 4
        let raw: RRSchedule
        do {
            raw = try RoundRobinScheduler.generate(
                playerCount: n,
                courts: courts,
                rounds: RoundRobinScheduler.defaultRounds,
                options: options
            )
        } catch let error as RRSchedulerError {
            switch error {
            case .tooFewPlayers(let actual):
                throw ScheduleServiceError.insufficientPlayers(minimum: Self.minimumPlayers, actual: actual)
            case .tooManyPlayers(let actual):
                throw ScheduleServiceError.tooManyPlayers(maximum: Self.maximumPlayers, actual: actual)
            default:
                throw error
            }
        }

        let rounds: [Round] = raw.rounds.map { rrRound in
            let matches: [CourtMatch] = rrRound.matches.map { match in
                CourtMatch(
                    court: match.court,
                    teamA: Team(
                        player1: players[match.team1[0]],
                        player2: players[match.team1[1]]
                    ),
                    teamB: Team(
                        player1: players[match.team2[0]],
                        player2: players[match.team2[1]]
                    )
                )
            }
            let byes = rrRound.byes.map { players[$0] }
            return Round(number: rrRound.number, matches: matches, byes: byes)
        }

        return Schedule(
            players: players,
            rounds: rounds,
            seed: raw.seed,
            stats: raw.stats
        )
    }
}
