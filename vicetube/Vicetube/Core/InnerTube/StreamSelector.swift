import Foundation

/// Turns a `/player` response into an `AVPlayer`-ready `PlaybackSource`.
///
/// Two rules drive everything here, both established by probing
/// (`docs/RESEARCH.md` §II.2–§II.4):
///
/// 1. **VOD prefers HLS.** Every `EXT-X-STREAM-INF` in YouTube's master
///    manifest declares an `AUDIO="<group>"` attribute, so a single
///    `AVPlayerItem` on `hlsManifestUrl` plays synchronised video and audio.
///    No `AVMutableComposition`, no DASH muxing, no segment stitching.
///
/// 2. **Audio must be filtered to `audio/mp4` before ranking by bitrate.**
///    YouTube's highest-bitrate audio is Opus in WebM (itag 249/250/251), which
///    `AVPlayer` cannot decode. Selecting it produces a silent failure that
///    looks like a network problem.
///
/// Live is the third rule: the `IOS` client serves no `hlsManifestUrl` for live
/// streams, so live is always the progressive audio track.
public enum StreamSelector {
    /// Audio itags known to be AAC in an MP4 container, best first.
    private static let preferredAudioITags = [140, 139]

    public static func select(
        from response: JSONValue,
        videoID: String,
        preferVideo: Bool
    ) throws -> PlaybackSource {
        let status = response["playabilityStatus"]?["status"]?.stringValue ?? "UNKNOWN"
        guard status == "OK" else {
            throw InnerTubeError.unplayable(
                status: status,
                reason: response["playabilityStatus"]?["reason"]?.stringValue
            )
        }

        let details = response["videoDetails"]
        let streaming = response["streamingData"]
        let formats = streaming?["adaptiveFormats"]?.arrayValue ?? []

        let title = details?["title"]?.stringValue ?? videoID
        // `videoDetails` spells it `isLiveContent`; some responses add `isLive`.
        let isLive = details?["isLiveContent"]?.boolValue
            ?? details?["isLive"]?.boolValue
            ?? false
        // `lengthSeconds` arrives as a string on the iOS client and as a number
        // on some web payloads; `doubleValue` accepts either.
        let durationSeconds = details?["lengthSeconds"]?.doubleValue
        let thumbnailURL = details?["thumbnail"]?["thumbnails"]?.arrayValue?
            .compactMap { $0["url"]?.stringValue }.last
            .flatMap(URL.init(string:))

        let hlsURL = streaming?["hlsManifestUrl"]?.stringValue.flatMap(URL.init(string:))
        let audioURL = bestAudioURL(in: formats)

        // Rule 1: VOD keeps video when asked and when HLS exists. Live never
        // does, because there is no HLS manifest to play.
        if preferVideo, !isLive, let hlsURL {
            return PlaybackSource(
                videoID: videoID,
                title: title,
                kind: .hls(hlsURL),
                isLive: false,
                durationSeconds: durationSeconds,
                thumbnailURL: thumbnailURL,
                expiresAt: expiry(of: hlsURL)
                    ?? expiry(of: audioURL)
                    ?? streamingExpiry(streaming)
            )
        }

        // Rule 2: audio-only fallback — filter to MP4 first, then rank.
        guard let audioURL else {
            throw InnerTubeError.noPlayableStream
        }

        return PlaybackSource(
            videoID: videoID,
            title: title,
            kind: .audio(audioURL),
            isLive: isLive,
            durationSeconds: durationSeconds,
            thumbnailURL: thumbnailURL,
            expiresAt: expiry(of: audioURL) ?? streamingExpiry(streaming)
        )
    }

    /// Absolute expiry encoded in a signed `googlevideo`/`manifest` URL.
    ///
    /// `/player` does **not** publish `expireAtMillis` (probed — the key is
    /// absent), so the epoch has to be read from the URL itself. Two shapes
    /// exist in the wild:
    /// `…/videoplayback?expire=1796056195&…` and
    /// `https://manifest.googlevideo.com/api/manifest/hls_variant/expire/1796056195/…`.
    static func expiry(of url: URL?) -> Date? {
        guard let url else { return nil }

        if let component = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "expire" })?.value,
           let seconds = TimeInterval(component) {
            return Date(timeIntervalSince1970: seconds)
        }

        guard let segments = URLComponents(url: url, resolvingAgainstBaseURL: false)?.path
            .split(separator: "/"),
            let marker = segments.firstIndex(of: "expire"),
            segments.indices.contains(marker + 1),
            let seconds = TimeInterval(segments[marker + 1])
        else { return nil }

        return Date(timeIntervalSince1970: seconds)
    }

    /// Last-resort expiry: how long `/player` says the URLs stay valid.
    private static func streamingExpiry(_ streaming: JSONValue?) -> Date? {
        streaming?["expiresInSeconds"]?.doubleValue.map { Date(timeIntervalSinceNow: $0) }
    }

    /// Best `audio/mp4` track: known AAC itags first, then anything MP4.
    ///
    /// WebM/Opus is filtered out here, before any ranking, because bitrate
    /// ranking alone would pick itag 251 (Opus) on almost every video.
    static func bestAudioURL(in formats: [JSONValue]) -> URL? {
        let playable = formats.filter { format in
            guard let mime = format["mimeType"]?.stringValue else { return false }
            guard mime.hasPrefix("audio/mp4") else { return false }
            return format["url"]?.stringValue != nil
        }

        for itag in preferredAudioITags {
            if let match = playable.first(where: { $0["itag"]?.intValue == itag }),
               let url = match["url"]?.stringValue.flatMap(URL.init(string:)) {
                return url
            }
        }

        let best = playable.max {
            ($0["bitrate"]?.intValue ?? 0) < ($1["bitrate"]?.intValue ?? 0)
        }
        return best?["url"]?.stringValue.flatMap(URL.init(string:))
    }
}
