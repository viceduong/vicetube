import Foundation
import MediaPlayer
import UIKit

/// Owns `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`.
///
/// CarPlay's audio UI is driven entirely by these two frameworks: the head unit
/// renders whatever is in `nowPlayingInfo` and forwards steering-wheel and
/// touch input through the remote command center. Getting artwork in there is
/// most of what makes the app feel native rather than like a web wrapper.
@MainActor
public final class NowPlayingCenter {
    private var artworkCache: [String: MPMediaItemArtwork] = [:]
    private var artworkTask: Task<Void, Never>?

    public var onPlay: (() -> Void)?
    public var onPause: (() -> Void)?
    public var onToggle: (() -> Void)?
    public var onNext: (() -> Void)?
    public var onPrevious: (() -> Void)?
    public var onSeek: ((TimeInterval) -> Void)?

    public init() {}

    // MARK: - Remote commands

    /// Registers every transport command exactly once.
    ///
    /// `addTarget(handler:)` hands back an opaque token that nobody needs — the
    /// handlers live for the whole process — so the results are discarded rather
    /// than stored.
    ///
    /// The handlers are not documented to run on the main thread, so each one
    /// acknowledges the command immediately and hops to the main actor before
    /// touching playback state. `NowPlayingCenter` is main-actor isolated and
    /// therefore implicitly `Sendable`, which makes the weak capture legal.
    public func registerRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        _ = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPlay?() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        _ = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPause?() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        _ = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onToggle?() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        _ = center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onNext?() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        _ = center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.onPrevious?() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        _ = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in self?.onSeek?(position) }
            return .success
        }
    }

    // MARK: - Now playing

    public func update(
        item: MediaItem?,
        elapsed: TimeInterval,
        duration: TimeInterval?,
        rate: Double,
        isLive: Bool
    ) {
        guard let item else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.channelName ?? "YouTube",
            MPNowPlayingInfoPropertyPlaybackRate: rate,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]

        if let duration, duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if isLive {
            info[MPNowPlayingInfoPropertyIsLiveStream] = true
        }

        if let existing = artworkCache[item.videoID] {
            info[MPMediaItemPropertyArtwork] = existing
        } else {
            // Publish the metadata immediately; artwork lands a moment later.
            loadArtwork(for: item)
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtwork(for item: MediaItem) {
        artworkTask?.cancel()
        guard let url = item.thumbnailURL else { return }

        artworkTask = Task { [weak self] in
            guard let self else { return }
            let data: Data
            do {
                let (payload, _) = try await URLSession.shared.data(from: url)
                data = payload
            } catch {
                return
            }
            guard !Task.isCancelled, let image = UIImage(data: data) else { return }

            await MainActor.run {
                let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                self.artworkCache[item.videoID] = artwork
                guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo,
                      info[MPMediaItemPropertyTitle] as? String == item.title
                else { return }
                info[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
    }
}
