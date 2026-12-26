import SwiftUI
import RoundRobinCore

enum Theme {
    static let courtGreen = Color("CourtGreen")
    static let byeAmber = Color("ByeAmber")
    static let minTap: CGFloat = 44
    static let cardRadius: CGFloat = 16
}

enum Copy {
    static let roundCount = RosterCapacity.roundCount

    static func players(_ n: Int) -> String {
        n == 1 ? "1 player" : "\(n) players"
    }

    static func courts(_ n: Int) -> String {
        n == 1 ? "1 court" : "\(n) courts"
    }

    static func byes(_ n: Int) -> String {
        n == 1 ? "1 bye" : "\(n) byes"
    }

    static func games(_ n: Int) -> String {
        n == 1 ? "1 game" : "\(n) games"
    }

    static func summary(players n: Int) -> String {
        let courts = n / 4
        let byes = n % 4
        return "\(Self.players(n)) · \(Self.courts(courts)) · \(Self.byes(byes))/round · \(roundCount) rounds"
    }

    static func roundTitle(_ round: Int) -> String {
        "Round \(round) of \(roundCount)"
    }
}

struct ToastMessage: Equatable, Identifiable {
    var id = UUID()
    var text: String
    var undoTitle: String? = nil
}

struct ToastBanner: View {
    let toast: ToastMessage
    var onUndo: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            Text(toast.text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let undoTitle = toast.undoTitle, let onUndo {
                Button(undoTitle, action: onUndo)
                    .font(.subheadline.weight(.bold))
                    .frame(minWidth: Theme.minTap, minHeight: Theme.minTap)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }
}

struct GeneratingOverlay: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                Text("Building 10-round schedule…")
                    .font(.headline)
            }
            .padding(28)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Building 10-round schedule")
    }
}
