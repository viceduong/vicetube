import Foundation

/// Channel video lists via the Atom feed.
///
/// The channel *Home tab* over InnerTube returns only `lockupViewModel`
/// entries and omits the full upload list, and the renderer tree there churns.
/// The Atom feed is better on every axis that matters for a subscription list:
/// stable XML, no auth, no InnerTube context, 15 latest uploads with id, title
/// and publish date. Verified live for `UC38IQsAvIsxxjztdMZQtwHA` and
/// `UCJ5v_MCY6GNUBTO8-D3XoAg`.
public actor RSSFeedClient {
    private let http: HTTPClient

    public init(http: HTTPClient = HTTPClient()) {
        self.http = http
    }

    public func latestVideos(channelID: String, limit: Int = 15) async throws -> [MediaItem] {
        guard let url = URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(channelID)") else {
            throw InnerTubeError.decoding("Malformed channel id")
        }

        var request = URLRequest(url: url)
        request.setValue("Vicetube/1.0", forHTTPHeaderField: "User-Agent")
        let data = try await http.data(for: request)
        // The feed carries the channel's *name*, never its id, so the id is
        // threaded in here — without it every row from a channel list would be
        // un-subscribable from.
        return Self.parse(data, channelID: channelID, limit: limit)
    }

    /// Parses the Atom feed's `<entry>` elements.
    ///
    /// Namespace prefixes are ignored by matching on local names, because the
    /// feed mixes `yt:videoId`, `media:group` and unprefixed elements.
    static func parse(_ data: Data, channelID: String?, limit: Int) -> [MediaItem] {
        let delegate = AtomFeedParser(channelID: channelID, limit: limit)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.parse()
        return delegate.entries
    }
}

private final class AtomFeedParser: NSObject, XMLParserDelegate {
    private(set) var entries: [MediaItem] = []
    private let channelID: String?
    private let limit: Int

    private var currentElement = ""
    private var buffer = ""
    private var insideEntry = false

    // Per-entry accumulators.
    private var videoID: String?
    private var title: String?
    private var channelName: String?
    private var thumbnailURL: URL?

    init(channelID: String?, limit: Int) {
        self.channelID = channelID
        self.limit = limit
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        currentElement = Self.localName(elementName)
        buffer = ""

        switch currentElement {
        case "entry":
            insideEntry = true
            videoID = nil
            title = nil
            channelName = nil
            thumbnailURL = nil
        case "thumbnail" where insideEntry:
            if let url = attributeDict["url"].flatMap(URL.init(string:)) {
                thumbnailURL = url
            }
        case "link" where insideEntry:
            // The canonical watch link doubles as a fallback id source.
            if videoID == nil, let href = attributeDict["href"],
               let id = Self.videoID(fromWatchURL: href) {
                videoID = id
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = Self.localName(elementName)
        let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)

        guard insideEntry else {
            if name == "entry" { insideEntry = false }
            return
        }

        switch name {
        case "videoId":
            if !text.isEmpty { videoID = text }
        case "title":
            if title == nil, !text.isEmpty { title = text }
        case "name":
            if channelName == nil, !text.isEmpty { channelName = text }
        case "entry":
            finishEntry()
        default:
            break
        }
        buffer = ""
    }

    private func finishEntry() {
        defer {
            insideEntry = false
            videoID = nil
            title = nil
            channelName = nil
            thumbnailURL = nil
        }
        guard entries.count < limit,
              let videoID,
              let title,
              !title.isEmpty
        else { return }

        entries.append(
            MediaItem(
                videoID: videoID,
                title: title,
                channelName: channelName,
                channelID: channelID,
                durationText: nil, // The Atom feed does not carry durations.
                thumbnailURL: thumbnailURL ?? MediaItem.thumbnail(videoID: videoID),
                isLive: false
            )
        )
    }

    private static func localName(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init) ?? name
    }

    private static func videoID(fromWatchURL value: String) -> String? {
        guard let components = URLComponents(string: value) else { return nil }
        return components.queryItems?.first { $0.name == "v" }?.value
    }
}
