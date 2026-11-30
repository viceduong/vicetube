import SwiftUI

/// Subscriptions and pinned playlists, with an inline add flow.
///
/// Channels resolve through `/browse` and their videos come from the Atom feed
/// (`RSSFeedClient`), which is stable where the channel Home tab is not.
struct LibraryView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var engine: PlaybackEngine
    @EnvironmentObject private var library: LibraryStore

    @State private var addTarget = ""
    @State private var expandedChannel: String?
    @State private var channelVideos: [String: [MediaItem]] = [:]
    @State private var loadingChannels: Set<String> = []
    @State private var errorMessage: String?

    var body: some View {
        NavigationView {
            List {
                Section("Add a channel") {
                    HStack {
                        TextField("@handle, name or UC… id", text: $addTarget)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Add") { Task { await addChannel() } }
                            .disabled(addTarget.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if let errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.orange)
                    }
                }

                Section("Subscriptions") {
                    if library.subscriptions.isEmpty {
                        Text("No subscriptions yet.").foregroundStyle(.secondary)
                    }
                    ForEach(library.subscriptions) { subscription in
                        DisclosureGroup(
                            isExpanded: Binding(
                                get: { expandedChannel == subscription.channelID },
                                set: { expanded in
                                    expandedChannel = expanded ? subscription.channelID : nil
                                    if expanded { Task { await loadVideos(for: subscription) } }
                                }
                            )
                        ) {
                            if loadingChannels.contains(subscription.channelID) {
                                ProgressView()
                            } else if let videos = channelVideos[subscription.channelID], !videos.isEmpty {
                                ForEach(videos) { video in
                                    Button {
                                        engine.play(video, in: videos, sourceTitle: subscription.title)
                                    } label: {
                                        MediaRow(item: video)
                                    }
                                    .buttonStyle(.plain)
                                }
                            } else {
                                Text("No recent uploads.").foregroundStyle(.secondary)
                            }
                        } label: {
                            HStack {
                                Text(subscription.title)
                                Spacer()
                                Button {
                                    library.removeSubscription(subscription)
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }

                Section("Playlists") {
                    if library.playlists.isEmpty {
                        Text("Pin a playlist from Search to see it here.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(library.playlists) { playlist in
                        Button {
                            Task { await playPlaylist(playlist) }
                        } label: {
                            Label(playlist.title, systemImage: "music.note.list")
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) {
                                library.removePlaylist(playlist)
                            }
                        }
                    }
                }

                Section("Recently played") {
                    if library.recents.isEmpty {
                        Text("Nothing yet.").foregroundStyle(.secondary)
                    }
                    ForEach(library.recents.prefix(20)) { entry in
                        Button {
                            engine.play(
                                entry.item,
                                in: library.recents.map(\.item),
                                sourceTitle: "Recently played"
                            )
                        } label: {
                            MediaRow(item: entry.item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("Clear recently played", role: .destructive) {
                            library.clearRecents()
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func addChannel() async {
        let target = addTarget.trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty else { return }
        errorMessage = nil
        do {
            let channel = try await environment.innerTube.channel(target)
            library.toggleSubscription(channel)
            addTarget = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadVideos(for subscription: Subscription) async {
        guard channelVideos[subscription.channelID] == nil else { return }
        loadingChannels.insert(subscription.channelID)
        defer { loadingChannels.remove(subscription.channelID) }
        do {
            let videos = try await environment.rss.latestVideos(channelID: subscription.channelID)
            channelVideos[subscription.channelID] = videos
        } catch {
            channelVideos[subscription.channelID] = []
        }
    }

    private func playPlaylist(_ playlist: SavedPlaylist) async {
        do {
            let result = try await environment.innerTube.playlist(playlist.playlistID)
            guard let first = result.page.items.first else { return }
            engine.play(first, in: result.page.items, sourceTitle: playlist.title)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
