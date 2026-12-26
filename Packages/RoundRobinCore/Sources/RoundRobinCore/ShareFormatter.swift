import Foundation

/// Plain-text schedule formatting for iMessage / SMS.
public enum ShareFormatter {
    public static func currentRound(schedule: Schedule, roundNumber: Int) -> String {
        let total = schedule.rounds.count
        let clamped = min(max(roundNumber, 1), max(total, 1))
        guard let round = schedule.round(number: clamped) ?? schedule.rounds.first else {
            return "Pickleball Round Robin - Round \(clamped) of \(total)"
        }

        var lines: [String] = [
            "Pickleball Round Robin - Round \(round.number) of \(total)"
        ]
        lines.append(contentsOf: roundLines(round))
        return lines.joined(separator: "\n")
    }

    public static func allRounds(schedule: Schedule) -> String {
        let n = schedule.playerCount
        let courts = schedule.courtCount
        let rounds = schedule.roundCount
        let playerWord = n == 1 ? "player" : "players"
        let courtWord = courts == 1 ? "court" : "courts"
        let roundWord = rounds == 1 ? "round" : "rounds"

        var lines: [String] = [
            "Pickleball Round Robin - \(n) \(playerWord), \(courts) \(courtWord), \(rounds) \(roundWord)"
        ]

        for (index, round) in schedule.rounds.enumerated() {
            lines.append("")
            lines.append("Round \(round.number)")
            lines.append(contentsOf: roundLines(round))
            if index == schedule.rounds.count - 1 {
                // Trailing newline omitted; joined lines already form the message.
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func roundLines(_ round: Round) -> [String] {
        var lines: [String] = round.matches.map { match in
            "Court \(match.court): \(match.teamA.displayName) vs \(match.teamB.displayName)"
        }
        if !round.byes.isEmpty {
            let names = round.byes.map(\.name).joined(separator: ", ")
            lines.append("Bye: \(names)")
        }
        return lines
    }
}
