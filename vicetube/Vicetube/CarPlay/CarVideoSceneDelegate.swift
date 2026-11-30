import SwiftUI
import UIKit

/// The drawable CarPlay scene.
///
/// This is *not* a CarPlay template scene — it is a plain `UIWindowScene` whose
/// role string is `UIWindowSceneSessionRoleCarPlay`, declared in `Info.plist`.
/// The system hands us a `UIWindowScene` backed by the head-unit display and we
/// put an ordinary view controller in it, which can draw video.
///
/// It only ever activates when the app is signed with
/// `com.apple.developer.carplay-video`. With `carplay-audio` alone the scene is
/// never connected and the app stays on `CarPlaySceneDelegate`. That asymmetry
/// is why the app is adaptive rather than choosing one route: it is correct
/// under whichever entitlements the signing profile actually carries.
public final class CarVideoSceneDelegate: UIResponder, UIWindowSceneDelegate {
    public var window: UIWindow?

    public func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        MainActor.assumeIsolated {
            let window = UIWindow(windowScene: windowScene)
            // The environment must be injected at the root: `CarVideoScreen`
            // reads `@Environment(AppEnvironment.self)`, and a modifier applied
            // inside its own body is evaluated after that read has already
            // failed with "No Observable object of type AppEnvironment found".
            window.rootViewController = UIHostingController(
                rootView: CarVideoScreen().environment(AppEnvironment.shared)
            )
            window.makeKeyAndVisible()
            self.window = window

            AppEnvironment.shared.hasCarDisplay = true
            AppEnvironment.shared.reconcileVideoPreference()
        }
    }

    public func sceneDidDisconnect(_ scene: UIScene) {
        MainActor.assumeIsolated {
            AppEnvironment.shared.hasCarDisplay = false
            AppEnvironment.shared.reconcileVideoPreference()
            window = nil
        }
    }
}

/// Minimal car video screen: the shared player surface plus the current title.
///
/// SwiftUI rather than a hand-built `UILabel` so the title follows
/// `engine.currentItem` through observation instead of needing a refresh hook.
///
/// It is intentionally spare. Anything interactive would be a distraction
/// violation on a head unit: playback control happens through the template
/// scene's Now Playing and through the steering wheel.
private struct CarVideoScreen: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black

            PlayerSurfaceView(surface: environment.engine.renderLayer)
                .ignoresSafeArea()

            if let item = environment.engine.currentItem {
                VStack(spacing: 2) {
                    Text(item.title)
                        .font(.headline)
                        .lineLimit(2)
                    if let channel = item.channelName {
                        Text(channel)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(.black.opacity(0.45))
            }
        }
    }
}
