import SwiftUI
import RoundRobinCore

struct RoundScheduleView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(spacing: 0) {
            roundPills
            ScrollView {
                if let schedule = store.schedule,
                   let round = schedule.round(number: store.session.selectedRound) {
                    VStack(spacing: 14) {
                        ForEach(round.matches) { match in
                            CourtCard(match: match)
                        }
                        if !round.byes.isEmpty {
                            ByeStrip(players: round.byes)
                        }
                    }
                    .padding(16)
                    .padding(.bottom, 12)
                }
            }
            roundBar
        }
    }

    private var roundPills: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(1...Copy.roundCount, id: \.self) { number in
                        let selected = store.session.selectedRound == number
                        let isCurrent = store.session.currentRoundMarker == number
                        Button {
                            store.selectRound(number)
                            Haptics.light()
                        } label: {
                            VStack(spacing: 4) {
                                Text("\(number)")
                                    .font(.headline.monospacedDigit())
                                    .frame(minWidth: Theme.minTap, minHeight: 36)
                                Circle()
                                    .fill(isCurrent ? Theme.courtGreen : Color.clear)
                                    .frame(width: 6, height: 6)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(
                                selected ? Theme.courtGreen.opacity(0.18) : Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(selected ? Theme.courtGreen : Color.clear, lineWidth: 2)
                            )
                        }
                        .buttonStyle(.plain)
                        .id(number)
                        .accessibilityLabel(pillLabel(number: number, selected: selected, current: isCurrent))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
            .onAppear {
                proxy.scrollTo(store.session.selectedRound, anchor: .center)
            }
            .onChange(of: store.session.selectedRound) { _, newValue in
                withAnimation {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private var roundBar: some View {
        HStack(spacing: 12) {
            Button {
                store.goToPreviousRound()
            } label: {
                Text("Prev")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.bordered)
            .disabled(store.session.selectedRound <= 1)

            Button {
                if store.session.selectedRound >= Copy.roundCount {
                    store.markDone()
                } else {
                    store.goToNextRound()
                }
            } label: {
                Text(store.session.selectedRound >= Copy.roundCount ? "Done" : "Next Round")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func pillLabel(number: Int, selected: Bool, current: Bool) -> String {
        if current {
            return "Round \(number) of \(Copy.roundCount), current"
        }
        if selected {
            return "Round \(number) of \(Copy.roundCount), selected"
        }
        return "Round \(number) of \(Copy.roundCount)"
    }
}

struct CourtCard: View {
    let match: CourtMatch
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("COURT \(match.court)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    teamStack(match.teamA, alignment: .leading)
                    vsPill
                    teamStack(match.teamB, alignment: .leading)
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    teamStack(match.teamA, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    vsPill
                    teamStack(match.teamB, alignment: .trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(voiceOverLabel)
    }

    private func teamStack(_ team: Team, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            partnerName(team.player1.name)
            partnerName(team.player2.name)
        }
    }

    private func partnerName(_ name: String) -> some View {
        Text(name)
            .font(.title2.weight(.bold))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .truncationMode(.tail)
    }

    private var vsPill: some View {
        Text("vs")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.quaternary, in: Capsule())
    }

    private var voiceOverLabel: String {
        "Court \(match.court). \(match.teamA.player1.name) and \(match.teamA.player2.name) versus \(match.teamB.player1.name) and \(match.teamB.player2.name)."
    }
}

struct ByeStrip: View {
    let players: [Player]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("BYE:")
                .font(.headline.weight(.heavy))
            Text(players.map(\.name).joined(separator: ", "))
                .font(.title3.weight(.semibold))
            Spacer(minLength: 0)
        }
        .foregroundStyle(.primary)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.byeAmber.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.byeAmber, lineWidth: 1.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bye: \(players.map(\.name).joined(separator: ", "))")
    }
}
