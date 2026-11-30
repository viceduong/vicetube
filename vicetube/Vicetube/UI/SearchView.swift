import SwiftUI

/// Search with infinite continuation paging.
///
/// Uses the `WEB` InnerTube client because the `IOS` client returns no inline
/// results for `/search` — only chips plus a continuation token.
///
/// The three scopes are not three endpoints: they are three `params` values sent
/// to the same `search` RPC, so paging has to remember which filter produced the
/// continuation token it is following.
struct SearchView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var engine: PlaybackEngine
    @EnvironmentObject private var library: LibraryStore

    @State private var query = ""
    @State private var scope: Scope = .videos
    @State private var items: [MediaItem] = []
    @State private var playlists: [PlaylistRef] = []
    @State private var continuation: String?
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var submittedQuery = ""
    /// The filter that produced the results currently on screen, and therefore
    /// the only filter whose continuation token is valid.
    @State private var appliedFilter: InnerTubeClient.SearchFilter = .videos

    enum Scope: String, CaseIterable {
        case videos = "Videos"
        case live = "Live"
        case playlists = "Playlists"

        var filter: InnerTubeClient.SearchFilter {
            switch self {
            case .videos: return .videos
            case .live: return .live
            case .playlists: return .playlists
            }
        }
    }

    var body: some View {
        NavigationView {
            List {
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }

                if !playlists.isEmpty {
                    Section("Playlists") {
                        ForEach(playlists) { playlist in
                            playlistRow(playlist)
                        }
                    }
                }

                Section {
                    ForEach(items) { item in
                        Button {
                            engine.play(
                                item,
                                in: items,
                                sourceTitle: sourceTitle
                            )
                        } label: {
                            MediaRow(item: item, isCurrent: isCurrent(item))
                        }
                        .buttonStyle(.plain)
                    }

                    if continuation != nil {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .onAppear { Task { await loadMore() } }
                    }
                } header: {
                    if !items.isEmpty {
                        Text(submittedQuery.isEmpty ? "Results" : "Results for “\(submittedQuery)”")
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Videos, channels, topics")
            .onSubmit(of: .search) { Task { await search(reset: true) } }
            .onChange(of: scope) { _ in
                // The filter is part of the query, so switching scope re-runs it
                // rather than leaving stale rows under a different chip.
                guard !submittedQuery.isEmpty else { return }
                Task { await search(reset: true) }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Picker("Scope", selection: $scope) {
                        ForEach(Scope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
            }
            .overlay {
                if isSearching && isEmpty {
                    ProgressView("Searching…")
                } else if isEmpty && !isSearching && !submittedQuery.isEmpty {
                    EmptyStateView(
                        title: "No results",
                        systemImage: "magnifyingglass",
                        message: "Nothing on YouTube matched “\(submittedQuery)” for this scope."
                    )
                } else if isEmpty && !isSearching {
                    EmptyStateView(
                        title: "Search YouTube",
                        systemImage: "magnifyingglass",
                        message: "Playback is audio-first; video plays in-app or on a CarPlay display when available."
                    )
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - Rows

    @ViewBuilder
    private func playlistRow(_ playlist: PlaylistRef) -> some View {
        let pinned = library.playlists.contains { $0.playlistID == playlist.playlistID }

        Button {
            Task { await openPlaylist(playlist) }
        } label: {
            HStack {
                Image(systemName: "music.note.list")
                    .foregroundStyle(.red)
                Text(playlist.title).lineLimit(2)
                Spacer(minLength: 0)
                if pinned {
                    Image(systemName: "pin.fill").foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .swipeActions(edge: .trailing) {
            if pinned {
                Button("Unpin", role: .destructive) {
                    library.removePlaylist(SavedPlaylist(playlist: playlist))
                }
            } else {
                Button("Pin") {
                    library.savePlaylist(playlist)
                }
                .accentColor(.red)
            }
        }
    }

    // MARK: - Actions

    private var isEmpty: Bool { items.isEmpty && playlists.isEmpty }

    private var sourceTitle: String {
        submittedQuery.isEmpty ? "Search" : "Search: \(submittedQuery)"
    }

    private func isCurrent(_ item: MediaItem) -> Bool {
        engine.currentItem?.videoID == item.videoID
    }

    private func search(reset: Bool) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSearching = true
        errorMessage = nil
        submittedQuery = trimmed
        appliedFilter = scope.filter

        if reset {
            items = []
            playlists = []
            continuation = nil
        }

        do {
            let page = try await environment.innerTube.search(trimmed, filter: appliedFilter)
            items = page.items
            playlists = page.playlists
            continuation = page.continuation
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }

    private func loadMore() async {
        guard let token = continuation, !isSearching else { return }
        isSearching = true
        do {
            let page = try await environment.innerTube.search(
                submittedQuery,
                filter: appliedFilter,
                continuation: token
            )
            let existingItems = Set(items.map(\.videoID))
            items.append(contentsOf: page.items.filter { !existingItems.contains($0.videoID) })

            let existingPlaylists = Set(playlists.map(\.playlistID))
            playlists.append(contentsOf: page.playlists.filter { !existingPlaylists.contains($0.playlistID) })

            continuation = page.continuation
        } catch {
            // A failed page must not wipe results already on screen.
            errorMessage = error.localizedDescription
            continuation = nil
        }
        isSearching = false
    }

    /// Opening a playlist from search: resolve its videos, then start the first.
    private func openPlaylist(_ playlist: PlaylistRef) async {
        do {
            let result = try await environment.innerTube.playlist(playlist.playlistID)
            guard let first = result.page.items.first else {
                errorMessage = "That playlist has no playable videos."
                return
            }
            engine.play(
                first,
                in: result.page.items,
                sourceTitle: result.title ?? playlist.title
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
