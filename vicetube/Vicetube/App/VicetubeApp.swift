import AVFoundation
import SwiftUI
import UIKit

@main
struct VicetubeApp: App {
    @State private var environment = AppEnvironment.shared

    init() {
        // One session, configured before any audio can start.
        try? AudioSessionController.activate()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment)
                .task {
                    environment.reconcileVideoPreference()
                }
        }
    }
}
