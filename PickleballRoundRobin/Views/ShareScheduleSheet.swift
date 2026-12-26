import SwiftUI
import UIKit
import RoundRobinCore

private enum ShareScope: String, CaseIterable, Identifiable {
    case currentRound
    case allRounds

    var id: String { rawValue }

    var title: String {
        switch self {
        case .currentRound: return "Current Round"
        case .allRounds: return "All 10 Rounds"
        }
    }
}

struct ShareScheduleSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var scope: ShareScope = .currentRound

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Share scope", selection: $scope) {
                    ForEach(ShareScope.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                ScrollView {
                    Text(shareText)
                        .font(.body.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(12)
                }
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack(spacing: 12) {
                    Button {
                        UIPasteboard.general.string = shareText
                        Haptics.success()
                        store.presentToast(ToastMessage(text: "Copied"), duration: 2)
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.bordered)

                    ShareLink(item: shareText) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
            .navigationTitle("Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                scope = store.session.viewMode == .byPlayer ? .allRounds : .currentRound
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var shareText: String {
        guard let schedule = store.schedule else { return "" }
        switch scope {
        case .currentRound:
            let roundNumber = store.session.viewMode == .byRound
                ? store.session.selectedRound
                : store.session.currentRoundMarker
            return ShareFormatter.currentRound(schedule: schedule, roundNumber: roundNumber)
        case .allRounds:
            return ShareFormatter.allRounds(schedule: schedule)
        }
    }
}
