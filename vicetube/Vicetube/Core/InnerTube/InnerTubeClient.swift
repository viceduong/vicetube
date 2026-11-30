import Foundation

/// The single gateway to YouTube's InnerTube API.
///
/// One client kind is chosen per call site according to the rules documented on
/// `InnerTubeClientKind`. Every response is decoded into `JSONValue` and handed
/// to `MediaExtractor`, so no method here knows a renderer name.
public actor InnerTubeClient {
    private let http: HTTPClient
    private let extractor = MediaExtractor()

    public init(http: HTTPClient = HTTPClient()) {
        self.http = http
    }

    // MARK: - Search

    /// Full-text search. One code path for every scope: the filter is a search
    /// `params` value, not a different endpoint, so videos, live and playlists
    /// differ only by `filter`.
    ///
    /// The response is harvested twice — videos and playlists — because a
    /// playlist search still embeds ordinary rows and a video search can surface
    /// playlists in its shelves.
    public func search(
        _ query: String,
        filter: SearchFilter = .videos,
        continuation: String? = nil
    ) async throws -> MediaPage {
        let body: JSONValue = continuation.map {
            .object([
                "context": InnerTubeClientKind.web.context,
                "continuation": .string($0),
            ])
        } ?? .object([
            "context": InnerTubeClientKind.web.context,
            "query": .string(query),
            "params": .string(filter.rawValue),
        ])

        let response = try await perform(rpc: "search", client: .web, body: body)
        return page(from: response)
    }

    /// The search filter `params` values YouTube's own UI sends, as canonical
    /// base64. Probed: YouTube accepts these both raw and percent-encoded, so
    /// the readable raw form is used.
    public enum SearchFilter: String, Sendable {
        case videos = "EgIQAQ=="
        case playlists = "EgIQAw=="
        case channels = "EgIQAg=="
        case live = "EgJAAQ=="
    }

    // MARK: - Playlists

    /// A playlist and its first page of videos.
    ///
    /// Playlists are browsed with the `VL`-prefixed id; a bare id returns HTTP
    /// 400. Videos arrive as `lockupViewModel`, which `MediaExtractor` handles.
    public func playlist(_ playlistID: String, continuation: String? = nil) async throws -> (title: String?, page: MediaPage) {
        let browseID = playlistID.hasPrefix("VL") ? playlistID : "VL\(playlistID)"
        let body: JSONValue = continuation.map {
            .object([
                "context": InnerTubeClientKind.web.context,
                "continuation": .string($0),
            ])
        } ?? .object([
            "context": InnerTubeClientKind.web.context,
            "browseId": .string(browseID),
        ])

        let response = try await perform(rpc: "browse", client: .web, body: body)
        let title = response["header"]?["pageHeaderRenderer"]?["pageTitle"]?.stringValue
            ?? response["header"]?["playlistHeaderRenderer"]?["title"]?["simpleText"]?.stringValue
        return (title, page(from: response))
    }

    // MARK: - Channels

    /// Resolves a channel page and pulls its canonical id plus avatar.
    public func channel(_ identifier: String) async throws -> ChannelRef {
        let browseID: String
        if identifier.hasPrefix("UC") {
            browseID = identifier
        } else if identifier.hasPrefix("@") {
            browseID = identifier
        } else {
            browseID = "@\(identifier)"
        }

        let body: JSONValue = .object([
            "context": InnerTubeClientKind.web.context,
            "browseId": .string(browseID),
        ])
        let response = try await perform(rpc: "browse", client: .web, body: body)

        let metadata = response["metadata"]?["channelMetadataRenderer"]
        let title = metadata?["title"]?.stringValue
            ?? response["header"]?["pageHeaderRenderer"]?["pageTitle"]?.stringValue
            ?? identifier
        let channelID = metadata?["externalId"]?.stringValue ?? browseID
        let avatar = metadata?["avatar"]?["thumbnails"]?.arrayValue?
            .compactMap { $0["url"]?.stringValue }.last

        return ChannelRef(
            channelID: channelID,
            title: title,
            handle: identifier.hasPrefix("@") ? identifier : nil,
            avatarURL: avatar.flatMap(URL.init(string:))
        )
    }

    // MARK: - Playback

    /// Resolves a video into a playable source.
    ///
    /// VOD resolves to server-muxed HLS (every `EXT-X-STREAM-INF` declares an
    /// audio group, so one item carries video and audio). Live resolves to an
    /// audio-only `audio/mp4` track, because YouTube does not serve HLS for
    /// live on the iOS client.
    public func playbackSource(videoID: String, preferVideo: Bool = true) async throws -> PlaybackSource {
        let body: JSONValue = .object([
            "context": InnerTubeClientKind.iOS.context,
            "videoId": .string(videoID),
            "contentCheckOk": .bool(true),
            "racyCheckOk": .bool(true),
        ])
        let response = try await perform(rpc: "player", client: .iOS, body: body)
        return try StreamSelector.select(from: response, videoID: videoID, preferVideo: preferVideo)
    }

    // MARK: - Transport

    private func perform(rpc: String, client: InnerTubeClientKind, body: JSONValue) async throws -> JSONValue {
        let request = try InnerTubeEndpoint.request(rpc: rpc, client: client, body: body)
        return try await http.json(for: request)
    }

    private func page(from response: JSONValue) -> MediaPage {
        MediaPage(
            items: extractor.items(from: response),
            playlists: extractor.playlists(from: response),
            continuation: extractor.continuation(from: response)
        )
    }
}
