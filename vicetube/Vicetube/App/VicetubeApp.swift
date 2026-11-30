import AVFoundation
import SwiftUI
import UIKit

@main
struct VicetubeApp: App {
    @StateObject private var environment = AppEnvironment.shared

    init() {
        // One session, configured before any audio can start.
        try? AudioSessionController.activate()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .vicetubeEnvironment(environment)
                .task {
                    environment.reconcileVideoPreference()
                }
        }
    }
}
