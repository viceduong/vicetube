import Combine
import Foundation

/// Durable user library: subscriptions, pinned playlists, recently played.
///
/// Persistence is a single JSON document in Application Support rather than
/// Core Data or SwiftData. The dataset is tiny and bounded (a few hundred
/// rows), the shape is fully `Codable`, and a human-readable file is worth more
/// here than a query engine — it makes the state inspectable during
/// development and trivially migratable later.
@MainActor
public final class LibraryStore: ObservableObject {
    @Published public private(set) var subscriptions: [Subscription] = []
    @Published public private(set) var playlists: [SavedPlaylist] = []
    @Published public private(set) var recents: [RecentEntry] = []

    private let fileURL: URL
    private let maximumRecents = 50

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL()
        load()
    }

    // MARK: - Subscriptions

    public func isSubscribed(to channelID: String) -> Bool {
        subscriptions.contains { $0.channelID == channelID }
    }

    public func toggleSubscription(_ channel: ChannelRef) {
        if let index = subscriptions.firstIndex(where: { $0.channelID == channel.channelID }) {
            subscriptions.remove(at: index)
        } else {
            subscriptions.insert(Subscription(channel: channel), at: 0)
        }
        persist()
    }

    public func removeSubscription(_ subscription: Subscription) {
        subscriptions.removeAll { $0.channelID == subscription.channelID }
        persist()
    }

    // MARK: - Playlists

    public func savePlaylist(_ playlist: PlaylistRef) {
        guard !playlists.contains(where: { $0.playlistID == playlist.playlistID }) else { return }
        playlists.insert(SavedPlaylist(playlist: playlist), at: 0)
        persist()
    }

    public func removePlaylist(_ playlist: SavedPlaylist) {
        playlists.removeAll { $0.playlistID == playlist.playlistID }
        persist()
    }

    // MARK: - Recents

    public func recordPlay(_ item: MediaItem) {
        recents.removeAll { $0.item.videoID == item.videoID }
        recents.insert(RecentEntry(item: item), at: 0)
        if recents.count > maximumRecents {
            recents.removeLast(recents.count - maximumRecents)
        }
        persist()
    }

    public func clearRecents() {
        recents.removeAll()
        persist()
    }

    // MARK: - Persistence

    private struct Document: Codable {
        var subscriptions: [Subscription]
        var playlists: [SavedPlaylist]
        var recents: [RecentEntry]

        static let empty = Document(subscriptions: [], playlists: [], recents: [])
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        guard let document = try? Self.decoder.decode(Document.self, from: data) else {
            // A corrupt library is not worth crashing over; start clean.
            return
        }
        subscriptions = document.subscriptions
        playlists = document.playlists
        recents = document.recents
    }

    private func persist() {
        let document = Document(subscriptions: subscriptions, playlists: playlists, recents: recents)
        do {
            let data = try Self.encoder.encode(document)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
        } catch {
            assertionFailure("Library persistence failed: \(error)")
        }
    }

    // Encoder and decoder share one date strategy. When they disagreed, every
    // persisted `Date` failed to decode and the whole document silently fell
    // back to empty on each launch.
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Vicetube/library.json")
    }
}
