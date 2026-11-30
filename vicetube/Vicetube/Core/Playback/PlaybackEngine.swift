import AVFoundation
import Combine
import Foundation
import UIKit

/// The app's single playback authority.
///
/// There is one `AVPlayer` for the whole process because there is one audio
/// route, one CarPlay session and one now-playing entry. CarPlay, the phone UI
/// and the remote command center all drive *this* object; nothing else touches
/// `AVPlayer` directly.
///
/// Two delivery paths exist and the engine does not care which it gets:
/// server-muxed HLS for VOD, progressive `audio/mp4` for live and for
/// audio-only mode. See `StreamSelector`.
@MainActor
public final class PlaybackEngine: ObservableObject {
    public enum State: Equatable {
        case idle
        case resolving(MediaItem)
        case playing
        case paused
        case failed(String)
    }

    // MARK: - Observable state

    @Published public private(set) var state: State = .idle
    @Published public private(set) var currentItem: MediaItem?
    @Published public private(set) var source: PlaybackSource?
    @Published public private(set) var elapsed: TimeInterval = 0
    @Published public private(set) var duration: TimeInterval?
    @Published public private(set) var isPlaying = false

    /// When `false` the engine requests an audio-only stream, which is what a
    /// car with no CarPlay video entitlement needs — and what saves bandwidth
    /// on cellular.
    @Published public var preferVideo = true

    public let queue = Queue()
    public let nowPlaying: NowPlayingCenter

    /// Called whenever a new item begins resolving. Used to record history.
    ///
    /// Explicitly `@MainActor` rather than a bare closure type: the only
    /// consumer writes to `LibraryStore`, which is main-actor isolated, and the
    /// annotation is what keeps that call site legal under stricter concurrency
    /// checking without a `Task` hop per track change.
    public var onItemStarted: (@MainActor (MediaItem) -> Void)?

    private let player: AVPlayer
    private let client: InnerTubeClient

    /// The one `AVPlayerLayer` in the process.
    ///
    /// `AVPlayerLayer` can only belong to a single superlayer, so the phone view
    /// and a CarPlay video window share this instance and whichever attached
    /// last owns the picture. That is the correct behaviour: video shows where
    /// it is being watched.
    ///
    /// Built eagerly in `init` rather than lazily: `AVPlayerLayer` must exist
    /// before the first view asks for it, and an `ObservableObject` publishes
    /// changes rather than recomputing, so there is nothing to defer.
    public let renderLayer: AVPlayerLayer

    // MARK: - Private

    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var resolveTask: Task<Void, Never>?
    private var liveReloadTask: Task<Void, Never>?

    /// `nowPlaying` is a required argument rather than a defaulted one: default
    /// argument expressions are evaluated in a nonisolated context, and
    /// `NowPlayingCenter` is main-actor isolated, so `= NowPlayingCenter()`
    /// cannot be formed here. The composition root builds it anyway.
    public init(
        client: InnerTubeClient,
        nowPlaying: NowPlayingCenter
    ) {
        // The player must exist before the layer that renders it, and both must
        // be assigned before any `self` use, so they are built from locals.
        let player = AVPlayer()
        self.player = player

        let renderLayer = AVPlayerLayer(player: player)
        renderLayer.videoGravity = .resizeAspect
        renderLayer.backgroundColor = UIColor.black.cgColor
        self.renderLayer = renderLayer

        self.client = client
        self.nowPlaying = nowPlaying

        configurePlayer()
        configureObservers()
        wireRemoteCommands()
    }

    // MARK: - Setup

    private func configurePlayer() {
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = true
    }

    private func configureObservers() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        // Tokens are deliberately not stored: the engine lives for the whole
        // process, so the observers are never removed.
        _ = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            // The closure is not statically isolated; hop explicitly.
            Task { @MainActor [weak self] in
                self?.handleTimeUpdate(time)
            }
        }

        _ = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handlePlaybackEnd()
            }
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                self?.handleInterruption(notification)
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                self?.handleRouteChange(notification)
            }
        }
    }

    private func wireRemoteCommands() {
        nowPlaying.onPlay = { [weak self] in self?.resume() }
        nowPlaying.onPause = { [weak self] in self?.pause() }
        nowPlaying.onToggle = { [weak self] in self?.togglePlayPause() }
        nowPlaying.onNext = { [weak self] in self?.playNext() }
        nowPlaying.onPrevious = { [weak self] in self?.playPrevious() }
        nowPlaying.onSeek = { [weak self] position in self?.seek(to: position) }
        nowPlaying.registerRemoteCommands()
    }

    // MARK: - Public control

    /// Plays one item, replacing the queue with a single-entry context unless a
    /// queue is supplied by the caller beforehand.
    public func play(_ item: MediaItem) {
        queue.replace(with: [item], startingAt: 0, sourceTitle: item.channelName ?? "YouTube")
        load(item)
    }

    public func play(_ item: MediaItem, in items: [MediaItem], sourceTitle: String) {
        queue.replace(with: items, startingAt: 0, sourceTitle: sourceTitle)
        queue.jump(to: item)
        load(item)
    }

    public func playNext() {
        guard let next = queue.advance(by: 1) else {
            // At the end of an un-repeated queue: stop cleanly rather than looping.
            pause()
            return
        }
        load(next)
    }

    public func playPrevious() {
        // Mirrors every music player: restart the track if we are past 3s.
        if elapsed > 3, duration ?? 0 > 0 {
            seek(to: 0)
            return
        }
        guard let previous = queue.advance(by: -1) else { return }
        load(previous)
    }

    public func togglePlayPause() {
        isPlaying ? pause() : resume()
    }

    public func resume() {
        guard currentItem != nil else { return }
        do {
            try AudioSessionController.activate()
        } catch {
            state = .failed("Audio session unavailable: \(error.localizedDescription)")
            return
        }
        player.play()
        isPlaying = true
        state = .playing
        publishNowPlaying()
    }

    public func pause() {
        player.pause()
        isPlaying = false
        state = .paused
        publishNowPlaying()
    }

    public func seek(to seconds: TimeInterval) {
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        elapsed = max(0, seconds)
        publishNowPlaying()
    }

    public func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentItem = nil
        source = nil
        state = .idle
        isPlaying = false
        elapsed = 0
        duration = nil
        nowPlaying.update(item: nil, elapsed: 0, duration: nil, rate: 0, isLive: false)
    }

    /// Re-resolves the current item against the *current* stream preference.
    ///
    /// Switching between video and audio-only mid-playback cannot be done with
    /// `AVPlayerItem` alone — the two are different URLs — so the item is
    /// resolved again and playback resumes at the position it had reached.
    public func reloadCurrentItem() {
        guard let item = currentItem else { return }
        let resumeAt = elapsed
        load(item, resumingAt: resumeAt)
    }

    // MARK: - Loading

    private func load(_ item: MediaItem, resumingAt offset: TimeInterval = 0) {
        resolveTask?.cancel()
        liveReloadTask?.cancel()

        currentItem = item
        state = .resolving(item)
        elapsed = offset
        // Only a hint until `/player` answers: list rows carry `H:MM:SS`, which
        // is what the car's progress bar shows during resolution.
        duration = item.durationSeconds.map { Double($0) }
        publishNowPlaying()
        onItemStarted?(item)

        resolveTask = Task { [weak self] in
            guard let self else { return }
            do {
                let resolved = try await self.client.playbackSource(
                    videoID: item.videoID,
                    preferVideo: self.preferVideo
                )
                guard !Task.isCancelled else { return }
                self.beginPlayback(of: resolved, item: item, at: offset)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.state = .failed(error.localizedDescription)
                self.isPlaying = false
            }
        }
    }

    private func beginPlayback(of resolved: PlaybackSource, item: MediaItem, at offset: TimeInterval = 0) {
        let url: URL
        switch resolved.kind {
        case let .hls(manifest): url = manifest
        case let .audio(track): url = track
        }

        // The stream URLs are pre-signed on the googlevideo host; a plain item
        // is enough and avoids assuming anything about byte ranges.
        let playerItem = AVPlayerItem(url: url)
        playerItem.preferredForwardBufferDuration = resolved.isLive ? 4 : 10
        player.replaceCurrentItem(with: playerItem)

        source = resolved
        currentItem = item
        duration = resolved.durationSeconds
        elapsed = offset

        do {
            try AudioSessionController.activate()
        } catch {
            state = .failed("Audio session unavailable: \(error.localizedDescription)")
            return
        }

        if offset > 0 {
            player.seek(to: CMTime(seconds: offset, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero)
        }
        player.play()
        isPlaying = true
        state = .playing
        publishNowPlaying()
    }

    // MARK: - Event handling

    private func handleTimeUpdate(_ time: CMTime) {
        guard time.isValid, !time.isIndefinite else { return }
        elapsed = time.seconds

        if duration == nil, let itemDuration = player.currentItem?.duration,
           itemDuration.isValid, !itemDuration.isIndefinite {
            let seconds = itemDuration.seconds
            // Live progressive streams report garbage durations; ignore them.
            if seconds.isFinite, seconds > 0, seconds < 86_400 {
                duration = seconds
            }
        }

        // Keep the car's progress bar honest without republishing every tick.
        if Int(elapsed) % 5 == 0 { publishNowPlaying() }
    }

    private func handlePlaybackEnd() {
        // A live audio stream ends when its chunk list is exhausted; re-resolve
        // to keep the radio playing instead of silently stopping.
        if source?.isLive == true {
            liveReloadTask?.cancel()
            liveReloadTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled, let self, let item = self.currentItem else { return }
                self.load(item)
            }
            return
        }

        guard let next = queue.nextForAutoAdvance() else {
            state = .paused
            isPlaying = false
            publishNowPlaying()
            return
        }
        load(next)
    }

    private func handleInterruption(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw)
        else { return }

        switch type {
        case .began:
            player.pause()
            isPlaying = false
            if state == .playing { state = .paused }
        case .ended:
            let options = (notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
            if options.contains(.shouldResume) { resume() }
        @unknown default:
            break
        }
        publishNowPlaying()
    }

    private func handleRouteChange(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw)
        else { return }

        // Unplugging headphones or leaving the car must not keep playing out
        // loud on the phone speaker.
        if reason == .oldDeviceUnavailable {
            pause()
        }
    }

    private func publishNowPlaying() {
        nowPlaying.update(
            item: currentItem,
            elapsed: elapsed,
            duration: duration,
            rate: isPlaying ? 1 : 0,
            isLive: source?.isLive ?? false
        )
    }
}
