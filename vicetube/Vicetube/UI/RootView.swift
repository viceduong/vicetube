import SwiftUI

/// The phone's top-level navigation.
///
/// Four purposes, in the order a listener actually reaches for them: what I was
/// playing, find something new, my subscriptions and playlists, and the video
/// itself when parked.
struct RootView: View {
    @State private var selection: Tab = .listen

    enum Tab: Hashable {
        case listen, search, library, video
    }

    var body: some View {
        TabView(selection: $selection) {
            ListenView()
                .tabItem { Label("Listen", systemImage: "play.circle") }
                .tag(Tab.listen)

            SearchView()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(Tab.search)

            LibraryView()
                .tabItem { Label("Library", systemImage: "books.vertical") }
                .tag(Tab.library)

            VideoView()
                .tabItem { Label("Video", systemImage: "rectangle.on.rectangle") }
                .tag(Tab.video)
        }
        .accentColor(.red)
    }
}

/// Now-playing on the phone: artwork, transport, and the queue.
struct ListenView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var engine: PlaybackEngine
    @EnvironmentObject private var queue: Queue

    var body: some View {
        NavigationView {
            Group {
                if let item = engine.currentItem {
                    player(for: item)
                } else {
                    EmptyStateView(
                        title: "Nothing playing",
                        systemImage: "play.slash",
                        message: "Search for a video or open your library to start listening."
                    )
                }
            }
            .navigationTitle("Listen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // A conditional `ToolbarItem` is only unambiguous with the iOS 16
                // `ToolbarContentBuilder` (`buildOptional`); on iOS 15 the builder
                // has no `if`, so the button is always present and merely
                // disabled. It stays visible on purpose: it is the only place
                // the channel of the current track can be subscribed to.
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        guard let item = engine.currentItem else { return }
                        Task { await toggleSubscribe(for: item) }
                    } label: {
                        Image(systemName: "dot.radiowaves.left.and.right")
                    }
                    .disabled(engine.currentItem == nil)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func player(for item: MediaItem) -> some View {
        VStack(spacing: 20) {
            AsyncImage(url: item.thumbnailURL) { phase in
                switch phase {
                case let .success(image):
                    image.resizable().aspectRatio(contentMode: .fit)
                default:
                    RoundedRectangle(cornerRadius: 12).fill(.quaternary)
                }
            }
            .frame(maxWidth: 320)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(radius: 8, y: 4)

            VStack(spacing: 4) {
                Text(item.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if let channel = item.channelName {
                    Text(channel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal)

            transport
            Spacer(minLength: 0)
            queueList
        }
        .padding(.top, 8)
        .overlay(alignment: .top) { statusBanner }
    }

    @ViewBuilder
    private var statusBanner: some View {
        switch engine.state {
        case let .resolving(item):
            Label("Preparing \(item.title)…", systemImage: "hourglass")
                .font(.caption)
                .padding(8)
                .background(.thinMaterial, in: Capsule())
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .padding(8)
                .background(.thinMaterial, in: Capsule())
        default:
            EmptyView()
        }
    }

    private var transport: some View {
        VStack(spacing: 8) {
            Slider(
                value: Binding(
                    get: { engine.elapsed },
                    set: { engine.seek(to: $0) }
                ),
                in: 0...max(engine.duration ?? 1, 1)
            )
            .disabled((engine.duration ?? 0) <= 0 || (engine.source?.isLive ?? false))

            HStack {
                Text(timeText(engine.elapsed))
                Spacer()
                Text(engine.source?.isLive == true ? "LIVE" : timeText(engine.duration ?? 0))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)

            HStack(spacing: 40) {
                Button { engine.playPrevious() } label: {
                    Image(systemName: "backward.fill").font(.title2)
                }
                Button { engine.togglePlayPause() } label: {
                    Image(systemName: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 54))
                }
                Button { engine.playNext() } label: {
                    Image(systemName: "forward.fill").font(.title2)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal)
    }

    private var queueList: some View {
        List {
            Section("Up next — \(queue.sourceTitle)") {
                ForEach(Array(queue.items.enumerated()), id: \.element.videoID) { index, item in
                    Button {
                        engine.play(item, in: queue.items, sourceTitle: queue.sourceTitle)
                    } label: {
                        MediaRow(item: item, isCurrent: queue.currentIndex == index)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.plain)
    }

    private func timeText(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }

    /// Subscribing from a track requires the channel's `UC…` id, which every
    /// surface carries alongside the video (see `MediaExtractor`). Falling back
    /// to the display name is a best effort: `/browse` accepts a handle, not a
    /// title.
    private func toggleSubscribe(for item: MediaItem) async {
        do {
            let channel: ChannelRef
            if let channelID = item.channelID {
                channel = try await environment.innerTube.channel(channelID)
            } else if let name = item.channelName {
                channel = try await environment.innerTube.channel(name)
            } else {
                return
            }

            if environment.library.isSubscribed(to: channel.channelID) {
                environment.library.removeSubscription(Subscription(channel: channel))
            } else {
                environment.library.toggleSubscription(channel)
            }
        } catch {
            // Silent by design: a failed subscribe must not interrupt playback.
        }
    }
}
