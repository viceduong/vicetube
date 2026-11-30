import Foundation
import Observation
import UIKit

/// Process-wide composition root.
///
/// There is exactly one player, one library and — while a car is attached — one
/// CarPlay coordinator. SwiftUI views read this through the environment rather
/// than constructing their own engines, which is what keeps the phone UI and
/// the head unit in lockstep.
@MainActor
@Observable
public final class AppEnvironment {
    public static let shared = AppEnvironment()

    public let engine: PlaybackEngine
    public let library: LibraryStore
    public let innerTube: InnerTubeClient
    public let rss: RSSFeedClient

    /// Set while a CarPlay session is connected.
    public var carPlayCoordinator: CarPlayCoordinator?
    /// True once a drawable car window exists, i.e. `carplay-video` is granted.
    public var hasCarDisplay = false

    /// The user's explicit "Audio only" choice. Kept here rather than on the
    /// engine so that `reconcileVideoPreference()` stays the single writer of
    /// `engine.preferVideo` — otherwise a settings toggle and an audio-route
    /// change would fight over the same flag.
    public var prefersAudioOnly = false

    private init() {
        // Ordering matters: the engine receives the environment's client rather
        // than building its own, so the network configuration exists exactly once.
        let innerTube = InnerTubeClient()
        self.innerTube = innerTube
        self.rss = RSSFeedClient()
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
