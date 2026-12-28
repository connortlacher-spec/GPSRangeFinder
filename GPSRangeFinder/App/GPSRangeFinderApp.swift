import SwiftUI

@main
struct GPSRangeFinderApp: App {
    @State private var app = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .tint(.rfAccent)
                .task { await app.restoreRound() }
        }
        .onChange(of: scenePhase) { _, phase in
            // Battery: GPS only runs while the app is visible and a round is active.
            switch phase {
            case .active: if app.round != nil { app.location.start() }
            case .background: app.location.stop()
            default: break
            }
        }
    }
}

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Group {
            if app.round != nil, app.course != nil {
                RoundView()
                    .transition(.move(edge: .trailing))
            } else {
                CourseListView()
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.snappy, value: app.round?.id)
    }
}

extension Color {
    /// Golf-green accent with strong contrast on dark backgrounds.
    static let rfAccent = Color(red: 0.30, green: 0.85, blue: 0.45)
    /// Sunlight-readable yellow for the target line and numbers.
    static let rfTarget = Color(red: 1.0, green: 0.84, blue: 0.20)
    static let rfWater = Color(red: 0.35, green: 0.65, blue: 1.0)
    static let rfBunker = Color(red: 0.95, green: 0.85, blue: 0.62)
}
