import CarPlay
import UIKit

/// Drives the CarPlay audio experience.
///
/// The public CarPlay framework has no video template, so the head-unit UI for
/// an app holding only `com.apple.developer.carplay-audio` is a list hierarchy
/// plus `CPNowPlayingTemplate`. That is what this class builds. When the
/// `carplay-video` entitlement is also granted, `CarVideoSceneDelegate` draws the
/// picture in a separate window and this template UI keeps driving transport.
///
/// There is deliberately no keyboard: CarPlay gives third-party apps no text
/// entry, so search-by-typing is not a thing here. The car surfaces what the
/// driver actually needs at 60 mph — what I was listening to, whom I follow, and
/// which playlists I pinned.
@MainActor
public final class CarPlayCoordinator {
    private let interfaceController: CPInterfaceController
    private let engine: PlaybackEngine
    private let library: LibraryStore
    private let client: InnerTubeClient
    private let rss: RSSFeedClient

    private let rootTemplate = CPListTemplate(title: "Vicetube", sections: [])

    public init(
        interfaceController: CPInterfaceController,
        engine: PlaybackEngine,
        library: LibraryStore,
        client: InnerTubeClient,
        rss: RSSFeedClient
    ) {
        self.interfaceController = interfaceController
        self.engine = engine
        self.library = library
        self.client = client
        self.rss = rss
    }

    public func start() {
        rootTemplate.trailingNavigationBarButtons = [nowPlayingButton()]
        interfaceController.setRootTemplate(rootTemplate, animated: false, completion: nil)
        rebuildRoot()
    }

    // MARK: - Root

    private func rebuildRoot() {
        var sections: [CPListSection] = []

        // Continue listening — the single most used entry point in a car.
        if !library.recents.isEmpty {
            let recents = library.recents.prefix(10).map(\.item)
            let items = recents.map { item in
                row(for: item, detail: item.channelName) { [weak self] in
                    guard let self else { return }
                    self.engine.play(item, in: Array(recents), sourceTitle: "Recently played")
                    self.presentNowPlaying()
                }
            }
            sections.append(CPListSection(items: items, header: "Recently played", sectionIndexTitle: nil))
        }

        // Subscriptions and playlists resolve lazily so the root list stays
        // instant on connect, when the head unit is waiting on us.
        if !library.subscriptions.isEmpty {
            let items = library.subscriptions.prefix(12).map { subscription in
                row(title: subscription.title, detail: "Channel") { [weak self] completion in
                    self?.pushChannelFeed(subscription.channelRef, completion: completion) ?? completion()
                }
            }
            sections.append(CPListSection(items: items, header: "Subscriptions", sectionIndexTitle: nil))
        }

        if !library.playlists.isEmpty {
            let items = library.playlists.prefix(12).map { playlist in
                row(title: playlist.title, detail: "Playlist") { [weak self] completion in
                    self?.pushPlaylist(playlist.playlistRef, completion: completion) ?? completion()
                }
            }
            sections.append(CPListSection(items: items, header: "Playlists", sectionIndexTitle: nil))
        }

        if sections.isEmpty {
            let empty = CPListItem(
                text: "Nothing saved yet",
                detailText: "Open Vicetube on your iPhone to search and subscribe"
            )
            sections.append(CPListSection(items: [empty], header: nil, sectionIndexTitle: nil))
        }

        rootTemplate.updateSections(sections)
    }

    // MARK: - Channel feeds

    private func pushChannelFeed(_ channel: ChannelRef, completion: @escaping () -> Void) {
        let template = loadingTemplate(title: channel.title)
        push(template, completion: completion)

        Task { [weak self] in
            guard let self else { return }
            do {
                let videos = try await self.rss.latestVideos(channelID: channel.channelID)
                self.show(videos, in: template, title: channel.title)
            } catch {
                self.show(error, in: template, title: "Couldn't load videos")
            }
        }
    }

    // MARK: - Playlists

    private func pushPlaylist(_ playlist: PlaylistRef, completion: @escaping () -> Void) {
        let template = loadingTemplate(title: playlist.title)
        push(template, completion: completion)

        Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await self.client.playlist(playlist.playlistID).page
                self.show(page.items, in: template, title: playlist.title)
            } catch {
                self.show(error, in: template, title: "Couldn't load playlist")
            }
        }
    }

    // MARK: - Template plumbing

    private func push(_ template: CPListTemplate, completion: @escaping () -> Void) {
        interfaceController.pushTemplate(template, animated: true) { _, _ in
            completion()
        }
    }

    /// A pushed template that starts empty and is filled in place.
    ///
    /// An empty template beats a synthetic "Loading…" row, which looked like a
    /// video that could be selected. The native spinner is the right affordance
    /// but only exists from iOS 18.4, so it is applied where available and older
    /// CarPlay versions show their standard empty state until the rows land.
    private func loadingTemplate(title: String) -> CPListTemplate {
        let template = CPListTemplate(title: title, sections: [])
        if #available(iOS 18.4, *) {
            template.showsSpinnerWhileEmpty = true
        }
        return template
    }

    private func show(_ videos: [MediaItem], in template: CPListTemplate, title: String) {
        guard !videos.isEmpty else {
            template.updateSections([
                CPListSection(
                    items: [CPListItem(text: "No videos", detailText: nil)],
                    header: nil,
                    sectionIndexTitle: nil
                ),
            ])
            return
        }

        let items = videos.map { video in
            row(for: video, detail: video.durationText) { [weak self] in
                guard let self else { return }
                self.engine.play(video, in: videos, sourceTitle: title)
                self.presentNowPlaying()
            }
        }
        template.updateSections([
            CPListSection(items: items, header: nil, sectionIndexTitle: nil),
        ])
        template.trailingNavigationBarButtons = [nowPlayingButton()]
    }

    private func show(_ error: Error, in template: CPListTemplate, title: String) {
        template.updateSections([
            CPListSection(
                items: [CPListItem(text: title, detailText: error.localizedDescription)],
                header: nil,
                sectionIndexTitle: nil
            ),
        ])
    }

    // MARK: - Now playing

    private func nowPlayingButton() -> CPBarButton {
        CPBarButton(title: "Now Playing") { [weak self] _ in
            self?.presentNowPlaying()
        }
    }

    private func presentNowPlaying() {
        let template = CPNowPlayingTemplate.shared
        // Play/pause/next/previous come from `MPRemoteCommandCenter`, so no
        // custom now-playing buttons are registered here.
        if let top = interfaceController.topTemplate, top === template { return }
        interfaceController.pushTemplate(template, animated: true, completion: nil)
    }

    // MARK: - Row construction

    /// A row with a deferred-action handler.
    ///
    /// `CPListItem` has no handler initializer — the callback is a settable
    /// property — so every row is built then wired.
    private func row(title: String, detail: String?, action: @escaping (@escaping () -> Void) -> Void) -> CPListItem {
        let item = CPListItem(text: title, detailText: detail)
        item.accessoryType = .disclosureIndicator
        item.handler = { _, completion in
            action(completion)
        }
        return item
    }

    private func row(for video: MediaItem, detail: String?, action: @escaping () -> Void) -> CPListItem {
        let item = row(title: video.title, detail: detail) { completion in
            action()
            completion()
        }
        // Lets the head unit draw its own playing indicator instead of the row
        // looking identical to everything else while it is the active stream.
        item.isPlaying = engine.currentItem?.videoID == video.videoID
        loadThumbnail(video.thumbnailURL, into: item)
        return item
    }

    /// CarPlay renders at most 60x60 pt; `hqdefault` is already downscaled by
    /// the CDN and cheap enough to fetch per visible row.
    private func loadThumbnail(_ url: URL?, into item: CPListItem) {
        guard let url else { return }
        Task { [weak item] in
            guard let payload = try? await URLSession.shared.data(from: url).0,
                  let image = UIImage(data: payload)
            else { return }
            // `CPListItem.image` is get-only; `setImage(_:)` is the setter.
            item?.setImage(Self.square(image))
        }
    }

    /// Centre-crops to a square in *pixel* space.
    ///
    /// `cgImage` is un-scaled, so a crop rect built from `image.size` points
    /// would cut the wrong region on a @2x/@3x image.
    private static func square(_ image: UIImage) -> UIImage {
        guard let cgImage = image.cgImage else { return image }
        let scale = image.scale
        let side = min(cgImage.width, cgImage.height)
        let rect = CGRect(
            x: (cgImage.width - side) / 2,
            y: (cgImage.height - side) / 2,
            width: side,
            height: side
        )
        guard let cropped = cgImage.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: scale, orientation: image.imageOrientation)
    }
}
