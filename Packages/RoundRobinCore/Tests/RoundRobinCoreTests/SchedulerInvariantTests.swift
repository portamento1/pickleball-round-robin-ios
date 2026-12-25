import XCTest
@testable import RoundRobinCore

final class SchedulerInvariantTests: XCTestCase {
    private let service = ScheduleService()
    private let sizes = [4, 5, 6, 7, 8, 10, 12, 13, 15, 16, 20, 24]

    func testInvariantsAcrossPlayerCounts() throws {
        for n in sizes {
            let players = makePlayers(n)
            let schedule = try service.generate(players: players, seed: 42)

            XCTAssertEqual(schedule.rounds.count, 8, "N=\(n) should produce 8 rounds")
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
    }

    func testDistinctSeedsProduceSchedules() throws {
        let players = makePlayers(12)
        let a = try service.generate(players: players, seed: 1)
        let b = try service.generate(players: players, seed: 2)
        XCTAssertEqual(a.rounds.count, 8)
        XCTAssertEqual(b.rounds.count, 8)
        XCTAssertEqual(a.seed, 1)
        XCTAssertEqual(b.seed, 2)
        // Regenerating without a seed must succeed and stamp a seed.
        let regenerated = try service.generate(players: players, seed: nil)
        XCTAssertEqual(regenerated.rounds.count, 8)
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

    func testFourPlayersCycleAllPartnerPairings() throws {
        let players = makePlayers(4)
        let schedule = try service.generate(players: players, seed: 7)

        var pairings = Set<Set<Set<UUID>>>()
        for round in schedule.rounds {
            XCTAssertEqual(round.matches.count, 1)
            XCTAssertTrue(round.byes.isEmpty)
            let match = round.matches[0]
            let pairA: Set<UUID> = [match.teamA.player1.id, match.teamA.player2.id]
            let pairB: Set<UUID> = [match.teamB.player1.id, match.teamB.player2.id]
            pairings.insert([pairA, pairB])
        }

        XCTAssertEqual(pairings.count, 3, "N=4 should cycle all 3 distinct partner pairings")
    }

    private func makePlayers(_ n: Int) -> [Player] {
        (0..<n).map { Player(name: "P\($0 + 1)") }
    }
}
