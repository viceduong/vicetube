import CarPlay
import UIKit

/// The audio-side CarPlay entry point.
///
/// Instantiated by the system for the `CPTemplateApplicationSceneSessionRoleApplication`
/// scene declared in `Info.plist`, which requires
/// `com.apple.developer.carplay-audio`. This is the whole of the supported
/// CarPlay surface for a non-entitled-video app.
public final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var coordinator: CarPlayCoordinator?

    public func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        // `UIResponder` is `@MainActor` in the SDK, but the delegate requirement
        // is not statically isolated, so the hop has to be spelled out.
        coordinator = MainActor.assumeIsolated {
            let environment = AppEnvironment.shared
            environment.reconcileVideoPreference()

            let coordinator = CarPlayCoordinator(
                interfaceController: interfaceController,
                engine: environment.engine,
                library: environment.library,
                client: environment.innerTube,
                rss: environment.rss
            )
            environment.carPlayCoordinator = coordinator
            coordinator.start()
            return coordinator
        }
    }

    public func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        coordinator = nil
        MainActor.assumeIsolated {
            AppEnvironment.shared.carPlayCoordinator = nil
            AppEnvironment.shared.reconcileVideoPreference()
        }
    }
}
