import XCTest
@testable import RoundRobinCore

final class ShareFormatterTests: XCTestCase {
    func testCurrentRoundWithByes() {
        let names = ["Ann", "Ben", "Cal", "Dee", "Eve", "Fay", "Gus", "Hal", "Ian", "Jo"]
        let players = names.map { Player(name: $0) }
        let sample = Round(
            number: 3,
            matches: [
                CourtMatch(
                    court: 1,
                    teamA: Team(player1: players[0], player2: players[1]),
                    teamB: Team(player1: players[2], player2: players[3])
                ),
                CourtMatch(
                    court: 2,
                    teamA: Team(player1: players[4], player2: players[5]),
                    teamB: Team(player1: players[6], player2: players[7])
                ),
            ],
            byes: [players[8], players[9]]
        )
        var rounds: [Round] = (1...8).map { n in
            Round(number: n, matches: sample.matches, byes: sample.byes)
        }
        rounds[2] = sample
        let schedule = Schedule(players: players, rounds: rounds, seed: 1, stats: dummyStats())

        let text = ShareFormatter.currentRound(schedule: schedule, roundNumber: 3)
        XCTAssertEqual(
            text,
            """
            Pickleball Round Robin - Round 3 of 8
            Court 1: Ann & Ben vs Cal & Dee
            Court 2: Eve & Fay vs Gus & Hal
            Bye: Ian, Jo
            """
        )
    }

    func testCurrentRoundOmitsByeLineWhenNone() {
        let schedule = makeEightPlayerSchedule()
        let text = ShareFormatter.currentRound(schedule: schedule, roundNumber: 1)
        XCTAssertFalse(text.contains("Bye:"))
        XCTAssertTrue(text.hasPrefix("Pickleball Round Robin - Round 1 of 8"))
        XCTAssertTrue(text.contains("Court 1:"))
        XCTAssertTrue(text.contains(" vs "))
        XCTAssertTrue(text.contains(" & "))
    }

    func testAllRoundsWithByes() {
        let names = ["Ann", "Ben", "Cal", "Dee", "Eve", "Fay", "Gus", "Hal", "Ian", "Jo"]
        let players = names.map { Player(name: $0) }
        var rounds: [Round] = []
        for n in 1...8 {
            rounds.append(
                Round(
                    number: n,
                    matches: [
                        CourtMatch(
                            court: 1,
                            teamA: Team(player1: players[0], player2: players[1]),
                            teamB: Team(player1: players[2], player2: players[3])
                        ),
                        CourtMatch(
                            court: 2,
                            teamA: Team(player1: players[4], player2: players[5]),
                            teamB: Team(player1: players[6], player2: players[7])
                        ),
                    ],
                    byes: [players[8], players[9]]
                )
            )
        }
        let schedule = Schedule(
            players: players,
            rounds: rounds,
            seed: 1,
            stats: dummyStats()
        )

        let text = ShareFormatter.allRounds(schedule: schedule)
        XCTAssertTrue(text.hasPrefix("Pickleball Round Robin - 10 players, 2 courts, 8 rounds\n"))
        XCTAssertTrue(text.contains("\nRound 1\nCourt 1: Ann & Ben vs Cal & Dee\nCourt 2: Eve & Fay vs Gus & Hal\nBye: Ian, Jo\n"))
        XCTAssertTrue(text.contains("\nRound 2\n"))
        XCTAssertTrue(text.contains("\nRound 8\n"))
        XCTAssertEqual(text.components(separatedBy: "Bye: Ian, Jo").count - 1, 8)
    }

    func testAllRoundsWithoutByes() {
        let schedule = makeEightPlayerSchedule()
        let text = ShareFormatter.allRounds(schedule: schedule)
        XCTAssertTrue(text.hasPrefix("Pickleball Round Robin - 8 players, 2 courts, 8 rounds"))
        XCTAssertFalse(text.contains("Bye:"))
        XCTAssertTrue(text.contains("Round 1"))
        XCTAssertTrue(text.contains("Round 8"))
    }

    func testGeneratedScheduleShareFormat() throws {
        let players = ["Ann", "Ben", "Cal", "Dee", "Eve"].map { Player(name: $0) }
        let schedule = try ScheduleService().generate(players: players, seed: 3)
        let current = ShareFormatter.currentRound(schedule: schedule, roundNumber: 1)
        XCTAssertTrue(current.hasPrefix("Pickleball Round Robin - Round 1 of 8\n"))
        XCTAssertTrue(current.contains("Court 1:"))
        XCTAssertTrue(current.contains("Bye:"))

        let all = ShareFormatter.allRounds(schedule: schedule)
        XCTAssertTrue(all.hasPrefix("Pickleball Round Robin - 5 players, 1 court, 8 rounds\n"))
        XCTAssertTrue(all.contains("\nRound 1\n"))
        XCTAssertTrue(all.contains("Bye:"))
    }

    private func makeEightPlayerSchedule() -> Schedule {
        let names = ["Ann", "Ben", "Cal", "Dee", "Eve", "Fay", "Gus", "Hal"]
        let players = names.map { Player(name: $0) }
        let rounds: [Round] = (1...8).map { n in
            Round(
                number: n,
                matches: [
                    CourtMatch(
                        court: 1,
                        teamA: Team(player1: players[0], player2: players[1]),
                        teamB: Team(player1: players[2], player2: players[3])
                    ),
                    CourtMatch(
                        court: 2,
                        teamA: Team(player1: players[4], player2: players[5]),
                        teamB: Team(player1: players[6], player2: players[7])
                    ),
                ],
                byes: []
            )
        }
        return Schedule(players: players, rounds: rounds, seed: 1, stats: dummyStats())
    }

    private func makeSchedule(names: [String], rounds: [Round]) -> Schedule {
        Schedule(
            players: names.map { Player(name: $0) },
            rounds: rounds,
            seed: 1,
            stats: dummyStats()
        )
    }

    private func dummyStats() -> RRScheduleStats {
        RRScheduleStats(
            partnerRepeats: 0,
            maxPartnerCount: 1,
            minOpponentCount: 0,
            maxOpponentCount: 1,
            byeSpread: 0,
            consecutiveByes: 0,
            backToBackPartnerRepeats: 0,
            cost: 0
        )
    }
}
