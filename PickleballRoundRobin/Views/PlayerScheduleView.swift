import SwiftUI
import RoundRobinCore

struct PlayerScheduleView: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""

    var body: some View {
        let schedule = store.schedule
        let players = filteredPlayers(schedule?.players ?? [])

        Group {
            if let schedule {
                List {
                    ForEach(players) { player in
                        Section {
                            ForEach(schedule.rounds) { round in
                                Button {
                                    store.jumpToRoundFromPlayerView(round.number)
                                } label: {
                                    PlayerRoundRow(
                                        player: player,
                                        round: round,
                                        isCurrent: round.number == store.session.currentRoundMarker
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            Text(header(for: player, schedule: schedule))
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .modifier(PlayerSearchModifier(enabled: (schedule.players.count >= 12), query: $query))
            } else {
                ContentUnavailableView("No schedule", systemImage: "sportscourt")
            }
        }
    }

    private func filteredPlayers(_ players: [Player]) -> [Player] {
        let sorted = players.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sorted }
        return sorted.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    private func header(for player: Player, schedule: Schedule) -> String {
        var games = 0
        var byes = 0
        for round in schedule.rounds {
            if round.byes.contains(where: { $0.id == player.id }) {
                byes += 1
            } else {
                games += 1
            }
        }
        if byes == 0 {
            return "\(player.name)  ·  \(Copy.games(games))"
        }
        return "\(player.name)  ·  \(Copy.games(games)) · \(Copy.byes(byes))"
    }
}

private struct PlayerSearchModifier: ViewModifier {
    let enabled: Bool
    @Binding var query: String

    func body(content: Content) -> some View {
        if enabled {
            content.searchable(text: $query, prompt: "Search players")
        } else {
            content
        }
    }
}

struct PlayerRoundRow: View {
    let player: Player
    let round: Round
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text("R\(round.number)")
                .font(.headline.monospacedDigit())
                .frame(width: 36, alignment: .leading)

            if let assignment = assignment {
                Text("Ct \(assignment.court)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .leading)
                Text("w/ \(assignment.partner)")
                    .font(.body.weight(.semibold))
                Text("vs \(assignment.opponents)")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text("BYE")
                    .font(.caption.weight(.heavy))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.byeAmber.opacity(0.4), in: Capsule())
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: Theme.minTap)
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(isCurrent ? Theme.courtGreen.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(voiceOver)
        .accessibilityHint("Jumps to this round")
    }

    private var assignment: (court: Int, partner: String, opponents: String)? {
        for match in round.matches {
            if match.teamA.player1.id == player.id {
                return (match.court, match.teamA.player2.name, match.teamB.displayName)
            }
            if match.teamA.player2.id == player.id {
                return (match.court, match.teamA.player1.name, match.teamB.displayName)
            }
            if match.teamB.player1.id == player.id {
                return (match.court, match.teamB.player2.name, match.teamA.displayName)
            }
            if match.teamB.player2.id == player.id {
                return (match.court, match.teamB.player1.name, match.teamA.displayName)
            }
        }
        return nil
    }

    private var voiceOver: String {
        if let assignment {
            return "Round \(round.number), court \(assignment.court), with \(assignment.partner), versus \(assignment.opponents)\(isCurrent ? ", current round" : "")"
        }
        return "Round \(round.number), bye\(isCurrent ? ", current round" : "")"
    }
}
