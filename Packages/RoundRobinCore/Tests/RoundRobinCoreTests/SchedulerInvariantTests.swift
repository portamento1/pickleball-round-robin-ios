import XCTest
@testable import RoundRobinCore

final class SchedulerInvariantTests: XCTestCase {
    private let service = ScheduleService()
    private let sizes = [4, 5, 6, 7, 8, 9, 10, 12, 13, 15, 16, 20, 24, 30, 35, 39, 40]

    func testInvariantsAcrossPlayerCounts() throws {
        for n in sizes {
            let players = makePlayers(n)
            let schedule = try service.generate(players: players, seed: 42)

            XCTAssertEqual(schedule.rounds.count, 10, "N=\(n) should produce 10 rounds")
            XCTAssertEqual(schedule.players.map(\.id), players.map(\.id))
            XCTAssertEqual(schedule.seed, 42)

            let expectedCourts = n / 4
            let expectedByes = n % 4

            for round in schedule.rounds {
                XCTAssertEqual(round.matches.count, expectedCourts, "N=\(n) round \(round.number) court count")
                XCTAssertEqual(round.byes.count, expectedByes, "N=\(n) round \(round.number) bye count")
                XCTAssertEqual(round.matches.map(\.court), Array(1...expectedCourts))

                var seen = Set<UUID>()
                for match in round.matches {
                    XCTAssertEqual(match.teamA.players.count, 2)
                    XCTAssertEqual(match.teamB.players.count, 2)
                    for player in match.players {
                        XCTAssertTrue(seen.insert(player.id).inserted, "N=\(n) duplicate player \(player.name) in round \(round.number)")
                    }
                }
                for bye in round.byes {
                    XCTAssertTrue(seen.insert(bye.id).inserted, "N=\(n) bye player \(bye.name) also scheduled in round \(round.number)")
                }
                XCTAssertEqual(seen.count, n, "N=\(n) round \(round.number) must include every player exactly once")
                XCTAssertEqual(seen, Set(players.map(\.id)))
            }

            XCTAssertLessThanOrEqual(schedule.stats.byeSpread, 1, "N=\(n) byeSpread")
            XCTAssertEqual(schedule.stats.consecutiveByes, 0, "N=\(n) consecutiveByes")
        }
    }

    func testDeterministicSeedReproducesSchedule() throws {
        let players = makePlayers(10)
        let a = try service.generate(players: players, seed: 99)
        let b = try service.generate(players: players, seed: 99)

        XCTAssertEqual(a.seed, 99)
        XCTAssertEqual(b.seed, 99)
        XCTAssertEqual(a.rounds, b.rounds)
        XCTAssertEqual(a.stats, b.stats)
        XCTAssertEqual(a.rounds.count, 10)
    }

    func testDistinctSeedsProduceSchedules() throws {
        let players = makePlayers(12)
        let a = try service.generate(players: players, seed: 1)
        let b = try service.generate(players: players, seed: 2)
        XCTAssertEqual(a.rounds.count, 10)
        XCTAssertEqual(b.rounds.count, 10)
        XCTAssertEqual(a.seed, 1)
        XCTAssertEqual(b.seed, 2)
        let regenerated = try service.generate(players: players, seed: nil)
        XCTAssertEqual(regenerated.rounds.count, 10)
    }

    func testInsufficientPlayersThrows() {
        for n in 0...3 {
            let players = makePlayers(n)
            XCTAssertThrowsError(try service.generate(players: players, seed: 1)) { error in
                XCTAssertEqual(
                    error as? ScheduleServiceError,
                    .insufficientPlayers(minimum: 4, actual: n)
                )
            }
        }
    }

    func testTooManyPlayersThrows() {
        let players = makePlayers(41)
        XCTAssertThrowsError(try service.generate(players: players, seed: 1)) { error in
            XCTAssertEqual(
                error as? ScheduleServiceError,
                .tooManyPlayers(maximum: 40, actual: 41)
            )
        }
    }

    func testFortyPlayersSucceeds() throws {
        let players = makePlayers(40)
        let schedule = try service.generate(players: players, seed: 5)
        XCTAssertEqual(schedule.rounds.count, 10)
        XCTAssertEqual(schedule.courtCount, 10)
        XCTAssertEqual(schedule.byesPerRound, 0)
        XCTAssertEqual(schedule.stats.consecutiveByes, 0)
        XCTAssertLessThanOrEqual(schedule.stats.byeSpread, 1)
    }

    func testFourPlayersCycleAllPartnerPairings() throws {
        let players = makePlayers(4)
        let schedule = try service.generate(players: players, seed: 7)

        var counts: [Set<Set<UUID>>: Int] = [:]
        for round in schedule.rounds {
            XCTAssertEqual(round.matches.count, 1)
            XCTAssertTrue(round.byes.isEmpty)
            let match = round.matches[0]
            let pairA: Set<UUID> = [match.teamA.player1.id, match.teamA.player2.id]
            let pairB: Set<UUID> = [match.teamB.player1.id, match.teamB.player2.id]
            counts[[pairA, pairB], default: 0] += 1
        }

        XCTAssertEqual(counts.count, 3, "N=4 should cycle all 3 distinct partner pairings")
        XCTAssertEqual(counts.values.sorted(), [3, 3, 4], "10 rounds should use the 3 pairings 4/3/3 times")
    }

    func testSchedulerConstants() {
        XCTAssertEqual(RoundRobinScheduler.defaultRounds, 10)
        XCTAssertEqual(RoundRobinScheduler.minPlayers, 4)
        XCTAssertEqual(RoundRobinScheduler.maxPlayers, 40)
        XCTAssertEqual(RoundRobinScheduler.version, "2.0.0")
        XCTAssertEqual(ScheduleService.roundCount, 10)
    }

    private func makePlayers(_ n: Int) -> [Player] {
        (0..<n).map { Player(name: "P\($0 + 1)") }
    }
}
