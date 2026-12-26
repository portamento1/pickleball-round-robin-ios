import SwiftUI

@main
struct PickleballRoundRobinApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(Theme.courtGreen)
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if store.session.schedule != nil {
                ScheduleView()
            } else {
                SetupView()
            }
        }
        .overlay {
            if store.showGeneratingOverlay {
                GeneratingOverlay()
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                ToastBanner(toast: toast) {
                    store.performToastUndo()
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: store.toast)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: store.showGeneratingOverlay)
        .alert("A schedule can have at most 40 players.", isPresented: Binding(
            get: { store.showTooManyPlayersAlert },
            set: { store.showTooManyPlayersAlert = $0 }
        )) {
            Button("OK", role: .cancel) {
                store.showTooManyPlayersAlert = false
            }
        }
    }
}
