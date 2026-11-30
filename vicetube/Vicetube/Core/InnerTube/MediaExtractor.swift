import Foundation

/// Harvests `MediaItem`s out of an InnerTube tree by *shape*, not renderer name.
///
/// YouTube renames renderers continuously — `videoRenderer` today,
/// `lockupViewModel` tomorrow, something else next quarter. Anchoring on names
/// means a silent empty list every time they ship. Instead this walker accepts
/// any object that carries a video-shaped identifier *and* a title, which
/// covers both live shapes:
///
/// | Field | `videoRenderer` (legacy) | `lockupViewModel` (current) |
/// |---|---|---|
/// | id | `videoId` | `contentId` |
/// | title | `title.runs[]` / `title.simpleText` | `metadata.lockupMetadataViewModel.title.content` |
/// | duration | `lengthText.simpleText` | `thumbnailBadgeViewModel.text` |
/// | thumbnail | `thumbnail.thumbnails[]` | `contentImage.thumbnailViewModel.image.sources[]` |
///
/// Document order is preserved and duplicates are dropped, so a video that
/// appears in both a shelf and the main list yields a single entry.
public struct MediaExtractor: Sendable {
    private static let videoIDPattern = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{11}$")
    private static let channelIDPattern = try! NSRegularExpression(pattern: "^UC[A-Za-z0-9_-]{22}$")
    private static let durationPattern = try! NSRegularExpression(pattern: "^\\d+(:\\d{2}){1,2}$")

    public init() {}

    public func items(from root: JSONValue) -> [MediaItem] {
        var collected: [MediaItem] = []
        var seen = Set<String>()
        walk(root) { candidate in
            guard seen.insert(candidate.videoID).inserted else { return }
            collected.append(candidate)
        }
        return collected
    }

    public func continuation(from root: JSONValue) -> String? {
        findContinuation(root)
    }

    /// Harvests playlist references. Playlists are not `MediaItem`s — they have no
    /// video id and are excluded from `items(from:)` — so they get their own pass.
    public func playlists(from root: JSONValue) -> [PlaylistRef] {
        var collected: [PlaylistRef] = []
        var seen = Set<String>()
        walkForPlaylists(root) { playlist in
            guard seen.insert(playlist.playlistID).inserted else { return }
            collected.append(playlist)
        }
        return collected
    }

    // MARK: - Tree walk

    private func walk(_ node: JSONValue, emit: (MediaItem) -> Void) {
        switch node {
        case let .object(dictionary):
            if let item = makeItem(from: dictionary) { emit(item) }
            for value in dictionary.values { walk(value, emit: emit) }
        case let .array(items):
            for value in items { walk(value, emit: emit) }
        case .string, .number, .bool, .null:
            return
        }
    }

    private func walkForPlaylists(_ node: JSONValue, emit: (PlaylistRef) -> Void) {
        switch node {
        case let .object(dictionary):
            if let playlist = makePlaylist(from: dictionary) { emit(playlist) }
            for value in dictionary.values { walkForPlaylists(value, emit: emit) }
        case let .array(items):
            for value in items { walkForPlaylists(value, emit: emit) }
        case .string, .number, .bool, .null:
            return
        }
    }

    /// Recognises one object as a video. Returns `nil` for every other kind of
    /// container — playlists, channels, shelves, buttons.
    private func makeItem(from object: [String: JSONValue]) -> MediaItem? {
        // Playlist lockups also carry `contentId`; exclude them explicitly.
        if object["contentType"]?.stringValue == "LOCKUP_CONTENT_TYPE_PLAYLIST" { return nil }
        if object["playlistId"] != nil { return nil }

        guard let videoID = videoIdentifier(in: object) else { return nil }
        // A non-empty title is what separates a real row from the dozens of
        // objects that merely embed a video id (menus, share sheets, endpoints).
        guard let title = titleText(in: object), !title.isEmpty else { return nil }

        return MediaItem(
            videoID: videoID,
            title: title,
            channelName: channelName(in: object),
            channelID: channelID(in: object),
            durationText: durationText(in: object),
            thumbnailURL: thumbnailURL(in: object) ?? MediaItem.thumbnail(videoID: videoID),
            isLive: isLive(in: object)
        )
    }

    /// Recognises one object as a playlist. Two shapes exist: the current lockup
    /// (`contentId` + `contentType == …PLAYLIST`) and the legacy
    /// `playlistRenderer` (`playlistId`).
    private func makePlaylist(from object: [String: JSONValue]) -> PlaylistRef? {
        let isLockup = object["contentType"]?.stringValue == "LOCKUP_CONTENT_TYPE_PLAYLIST"
        let identifier = object["playlistId"]?.stringValue
            ?? (isLockup ? object["contentId"]?.stringValue : nil)
        guard let identifier, !identifier.isEmpty,
              let title = titleText(in: object), !title.isEmpty
        else { return nil }
        return PlaylistRef(playlistID: identifier, title: title)
    }

    private func videoIdentifier(in object: [String: JSONValue]) -> String? {
        for key in ["videoId", "contentId", "videoID"] {
            if let value = object[key]?.stringValue, Self.isVideoID(value) { return value }
        }
        if let value = object["watchEndpoint"]?["videoId"]?.stringValue, Self.isVideoID(value) {
            return value
        }
        return nil
    }

    private func titleText(in object: [String: JSONValue]) -> String? {
        if let title = object["title"] {
            if let simple = title["simpleText"]?.stringValue, !simple.isEmpty { return simple }
            if let runs = title["runs"]?.arrayValue {
                let joined = runs.compactMap { $0["text"]?.stringValue }.joined()
                if !joined.isEmpty { return joined }
            }
            if let direct = title.stringValue, !direct.isEmpty { return direct }
        }
        if let content = object["metadata"]?["lockupMetadataViewModel"]?["title"]?["content"]?.stringValue,
           !content.isEmpty {
            return content
        }
        return nil
    }

    private func channelName(in object: [String: JSONValue]) -> String? {
        for key in ["longBylineText", "ownerText", "shortBylineText"] {
            if let text = object[key]?["runs"]?[0]?["text"]?.stringValue, !text.isEmpty { return text }
        }
        return nil
    }

    /// The uploader's UC id, wherever this shape happens to bury its browse
    /// endpoint. A shape-scoped search is the only lookup that survives YouTube
    /// moving the field from `ownerText` to a `commandRuns` metadata row.
    private func channelID(in object: [String: JSONValue]) -> String? {
        firstMatchingString(where: Self.isChannelID, in: .object(object))
    }

    private func firstMatchingString(
        where predicate: (String) -> Bool,
        in node: JSONValue
    ) -> String? {
        switch node {
        case let .object(dictionary):
            for value in dictionary.values {
                if let found = firstMatchingString(where: predicate, in: value) { return found }
            }
            return nil
        case let .array(items):
            for value in items {
                if let found = firstMatchingString(where: predicate, in: value) { return found }
            }
            return nil
        case let .string(value):
            return predicate(value) ? value : nil
        default:
            return nil
        }
    }

    private func durationText(in object: [String: JSONValue]) -> String? {
        if let simple = object["lengthText"]?["simpleText"]?.stringValue, Self.isDuration(simple) {
            return simple
        }
        if let overlays = object["thumbnailOverlays"]?.arrayValue {
            for overlay in overlays {
                let text = overlay["thumbnailOverlayTimeStatusRenderer"]?["text"]?["simpleText"]?.stringValue
                if let text, Self.isDuration(text) { return text }
            }
        }
        // Current shape: the duration is a badge drawn over the thumbnail.
        if let badge = firstString(atKeyPath: ["thumbnailBadgeViewModel", "text"], in: .object(object)),
           Self.isDuration(badge) {
            return badge
        }
        return nil
    }

    private func thumbnailURL(in object: [String: JSONValue]) -> URL? {
        if let sources = object["contentImage"]?["thumbnailViewModel"]?["image"]?["sources"]?.arrayValue {
            let best = sources.compactMap { $0["url"]?.stringValue }.max { $0.count < $1.count }
            if let best, let url = URL(string: best) { return url }
        }
        if let thumbnails = object["thumbnail"]?["thumbnails"]?.arrayValue {
            let best = thumbnails.compactMap { $0["url"]?.stringValue }.last
            if let best, let url = URL(string: best) { return url }
        }
        return nil
    }

    private func isLive(in object: [String: JSONValue]) -> Bool {
        if object["isLiveNow"]?.boolValue == true { return true }
        if let badges = object["badges"]?.arrayValue {
            for badge in badges {
                if let label = badge["metadataBadgeRenderer"]?["label"]?.stringValue,
                   label.uppercased().contains("LIVE") {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Helpers

    /// Depth-first search for the first string found at `keyPath` anywhere
    /// beneath `node`. Used for fields whose wrapper depth is not guaranteed.
    private func firstString(atKeyPath keyPath: [String], in node: JSONValue) -> String? {
        if keyPath.isEmpty { return node.stringValue }
        switch node {
        case let .object(dictionary):
            if let next = dictionary[keyPath[0]] {
                if let found = firstString(atKeyPath: Array(keyPath.dropFirst()), in: next) {
                    return found
                }
            }
            for value in dictionary.values {
                if let found = firstString(atKeyPath: keyPath, in: value) { return found }
            }
            return nil
        case let .array(items):
            for value in items {
                if let found = firstString(atKeyPath: keyPath, in: value) { return found }
            }
            return nil
        default:
            return nil
        }
    }

    private func findContinuation(_ node: JSONValue) -> String? {
        switch node {
        case let .object(dictionary):
            for key in ["continuationCommand", "nextContinuationData", "reloadContinuationData"] {
                if let token = dictionary[key]?["token"]?.stringValue, !token.isEmpty { return token }
            }
            for value in dictionary.values {
                if let found = findContinuation(value) { return found }
            }
            return nil
        case let .array(items):
            for value in items {
                if let found = findContinuation(value) { return found }
            }
            return nil
        default:
            return nil
        }
    }

    private static func isVideoID(_ value: String) -> Bool {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return videoIDPattern.firstMatch(in: value, range: range) != nil
    }

    private static func isChannelID(_ value: String) -> Bool {
        guard value.hasPrefix("UC") else { return false }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return channelIDPattern.firstMatch(in: value, range: range) != nil
    }

    private static func isDuration(_ value: String) -> Bool {
        // Live streams report no length, and the "LIVE" badge must not parse as one.
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return durationPattern.firstMatch(in: value, range: range) != nil
    }
}
