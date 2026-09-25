import SwiftUI

@main
struct LiftCycleWatchApp: App {
    @StateObject private var model = WorkoutModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
    }
}
