import Combine
import Foundation
import SwiftUI

/// Process-wide composition root.
///
/// There is exactly one player, one library and — while a car is attached — one
/// CarPlay coordinator. SwiftUI views read this through the environment rather
/// than constructing their own engines, which is what keeps the phone UI and
/// the head unit in lockstep.
///
/// Observation is per object, not per property: a view that reads
/// `engine.currentItem` observes the *engine*, so `engine`, `library` and
/// `queue` are injected alongside the environment by
/// `View.vicetubeEnvironment(_:)`. Reading them through `environment` still
/// works, it just will not invalidate the view.
@MainActor
public final class AppEnvironment: ObservableObject {
    public static let shared = AppEnvironment()

    public let engine: PlaybackEngine
    public let library: LibraryStore
    public let innerTube: InnerTubeClient
    public let rss: RSSFeedClient

    /// Set while a CarPlay session is connected.
    @Published public var carPlayCoordinator: CarPlayCoordinator?
    /// True once a drawable car window exists, i.e. `carplay-video` is granted.
    @Published public var hasCarDisplay = false

    /// The user's explicit "Audio only" choice. Kept here rather than on the
    /// engine so that `reconcileVideoPreference()` stays the single writer of
    /// `engine.preferVideo` — otherwise a settings toggle and an audio-route
    /// change would fight over the same flag.
    @Published public var prefersAudioOnly = false

    /// The engine's queue, re-exposed so the environment can hand the whole
    /// observable graph to a scene in one call.
    public var queue: Queue { engine.queue }

    private init() {
        // Ordering matters: one HTTP client serves every InnerTube and RSS
        // request, and the engine receives the environment's client rather than
        // building its own, so network configuration exists exactly once.
        let http = HTTPClient()
        let innerTube = InnerTubeClient(http: http)
        self.innerTube = innerTube
        self.rss = RSSFeedClient(http: http)
        self.library = LibraryStore()
        self.engine = PlaybackEngine(client: innerTube, nowPlaying: NowPlayingCenter())

        engine.queue.isRepeatEnabled = false
        attachLibraryToEngine()
    }

    /// The engine and library are otherwise independent; this is the single
    /// wire between them, so "recently played" is recorded for every code path
    /// (phone, CarPlay, remote command) without duplication.
    private func attachLibraryToEngine() {
        engine.onItemStarted = { [weak self] item in
            self?.library.recordPlay(item)
        }
    }

    /// Video should only be requested when something can actually draw it and
    /// the user has not opted out. In a car with audio-only entitlement that
    /// means never, which keeps the stream small and the session stable on weak
    /// cellular.
    ///
    /// Restarting the current item when the decision changes is what makes the
    /// toggle take effect mid-playback without the view having to know about
    /// stream selection.
    public func reconcileVideoPreference() {
        let wantsVideo = !prefersAudioOnly && (!AudioSessionController.isCarPlayRoute || hasCarDisplay)
        guard wantsVideo != engine.preferVideo else { return }
        engine.preferVideo = wantsVideo
        engine.reloadCurrentItem()
    }
}

extension View {
    /// Injects every observable in the graph.
    ///
    /// Two scenes build root views — the phone window and the CarPlay video
    /// window — and both need the same set, so the wiring lives in one place
    /// and a view can never find a hole in its environment.
    public func vicetubeEnvironment(_ environment: AppEnvironment) -> some View {
        self
            .environmentObject(environment)
            .environmentObject(environment.engine)
            .environmentObject(environment.library)
            .environmentObject(environment.queue)
    }
}
