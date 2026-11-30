import Foundation

/// A channel the user follows, as persisted.
public struct Subscription: Identifiable, Hashable, Codable, Sendable {
    public var id: String { channelID }
    public let channelID: String
    public let title: String
    public let handle: String?
    public let avatarURL: URL?
    public let addedAt: Date

    public init(channel: ChannelRef, addedAt: Date = .now) {
        self.channelID = channel.channelID
        self.title = channel.title
        self.handle = channel.handle
        self.avatarURL = channel.avatarURL
        self.addedAt = addedAt
    }

    public var channelRef: ChannelRef {
        ChannelRef(channelID: channelID, title: title, handle: handle, avatarURL: avatarURL)
    }
}

/// A playlist the user pinned, as persisted.
public struct SavedPlaylist: Identifiable, Hashable, Codable, Sendable {
    public var id: String { playlistID }
    public let playlistID: String
    public let title: String
    public let addedAt: Date

    public init(playlist: PlaylistRef, addedAt: Date = .now) {
        self.playlistID = playlist.playlistID
        self.title = playlist.title
        self.addedAt = addedAt
    }

    public var playlistRef: PlaylistRef {
        PlaylistRef(playlistID: playlistID, title: title)
    }
}

/// One entry in the recently-played list.
public struct RecentEntry: Identifiable, Hashable, Codable, Sendable {
    public var id: String { item.videoID }
    public let item: MediaItem
    public var playedAt: Date

    public init(item: MediaItem, playedAt: Date = .now) {
        self.item = item
        self.playedAt = playedAt
    }
}
