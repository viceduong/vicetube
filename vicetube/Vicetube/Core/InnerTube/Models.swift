import Foundation

/// One playable video as it appears in any YouTube surface.
public struct MediaItem: Identifiable, Hashable, Codable, Sendable {
    public let videoID: String
    public let title: String
    public let channelName: String?
    /// The uploader's `UC…` id, harvested from the same object that carries the
    /// video. Subscribing needs it: `/browse` only accepts a UC id or a handle,
    /// so resolving by display name fails for every channel with a space in it.
    public let channelID: String?
    public let durationText: String?
    public let thumbnailURL: URL?
    public let isLive: Bool

    public var id: String { videoID }

    public init(
        videoID: String,
        title: String,
        channelName: String? = nil,
        channelID: String? = nil,
        durationText: String? = nil,
        thumbnailURL: URL? = nil,
        isLive: Bool = false
    ) {
        self.videoID = videoID
        self.title = title
        self.channelName = channelName
        self.channelID = channelID
        self.durationText = durationText
        self.thumbnailURL = thumbnailURL ?? Self.thumbnail(videoID: videoID)
        self.isLive = isLive
    }

    /// `i.ytimg.com` serves every thumbnail deterministically; no API round trip.
    public static func thumbnail(videoID: String) -> URL? {
        URL(string: "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg")
    }

    /// Seconds parsed from a `H:MM:SS` / `MM:SS` label, when present.
    public var durationSeconds: Int? {
        guard let text = durationText else { return nil }
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard (2...3).contains(parts.count) else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}

/// A page of results plus the token needed to continue.
///
/// One search response can carry both videos and playlists, so both are
/// harvested from the same payload instead of issuing a second request.
public struct MediaPage: Sendable {
    public let items: [MediaItem]
    public let playlists: [PlaylistRef]
    public let continuation: String?

    public init(items: [MediaItem], playlists: [PlaylistRef] = [], continuation: String?) {
        self.items = items
        self.playlists = playlists
        self.continuation = continuation
    }

    public static let empty = MediaPage(items: [], continuation: nil)
}

/// A channel as resolved from a handle, URL or ID.
public struct ChannelRef: Identifiable, Hashable, Codable, Sendable {
    public let channelID: String
    public let title: String
    public let handle: String?
    public let avatarURL: URL?

    public var id: String { channelID }
}

/// A playlist reference.
public struct PlaylistRef: Identifiable, Hashable, Codable, Sendable {
    public let playlistID: String
    public let title: String

    public var id: String { playlistID }
}

/// Everything needed to start playback, resolved per content class.
public struct PlaybackSource: Sendable {
    public enum Kind: Sendable {
        /// Server-muxed HLS: `AVPlayerItem` plays video and audio together.
        case hls(URL)
        /// Progressive/DASH audio-only track (live streams, or forced audio mode).
        case audio(URL)
    }

    public let videoID: String
    public let title: String
    public let kind: Kind
    public let isLive: Bool
    public let durationSeconds: Double?
    public let thumbnailURL: URL?
    public let expiresAt: Date?

    public var allowsVideo: Bool {
        if case .hls = kind { return true }
        return false
    }
}
