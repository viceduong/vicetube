# Research: how YouTube reaches a CarPlay display

Date of research: session of this commit. Everything below was verified by
running code, not by reading marketing pages, except where marked **[doc]**.

---

## 1. Prior art

| Project | Licence | Stack | Route to the car screen |
| --- | --- | --- | --- |
| [`Avangelista/CarTube`](https://github.com/Avangelista/CarTube) | GPL-3.0 (archived) | Swift + WKWebView + injected JS | raw `UIWindow` on a CarPlay window scene |
| [`sa4hnd/YouDash`](https://github.com/sa4hnd/YouDash) | GPL-3.0 | Objective-C + Swift, hooks a real YouTube IPA | app-local surface, same window-scene route |
| [`rPlayAI/cafari-lite`](https://github.com/rPlayAI/cafari-lite) | MIT | Swift, ~400 LOC | raw `UIWindow` on a CarPlay window scene |
| **Vicetube** (this repo) | — | Swift, native UI + AVPlayer on HLS | both window scene **and** audio templates |

All three prior projects converge on the same primitive. None of them is a
template app.

## 2. There is no video template

The CarPlay framework (`CarPlay.framework`) exposes template families for:
audio, communication, EV charging, parking, navigation, driving task, quick
food ordering. **There is no video template and no API to draw arbitrary
video inside a template.**

Consequence: `CPListTemplate` / `CPNowPlayingTemplate` can never show video.
Anything that shows video in CarPlay must be a plain `UIWindowScene`.

## 3. The window-scene route

```swift
// Info.plist
<key>UIWindowSceneSessionRoleCarPlay</key>
<array><dict>
  <key>UISceneClassName</key><string>UIWindowScene</string>   <!-- NOT CPTemplateApplicationScene -->
  <key>UISceneDelegateClassName</key><string>$(PRODUCT_MODULE_NAME).CarPlayWindowSceneDelegate</string>
</dict></array>
```

The delegate is a plain `UIWindowSceneDelegate`. It builds a `UIWindow` and
sets any `UIViewController` as root; the head unit draws it and forwards
touches.

`UISceneSession.Role` has **no Swift member** for this role, so it is compared
against the raw string `"UIWindowSceneSessionRoleCarPlay"`.

## 4. The entitlement gate — the real constraint

`vicetube/Vicetube.entitlements` requires, for the drawable window:

```xml
<key>com.apple.developer.carplay-video</key><true/>
<key>com.apple.developer.carplay-audio</key><true/>
```

Both. Signing with `carplay-video` alone installs fine and the car scene is
simply never created. This is stated in `cafari-lite/CarPlay.entitlements` and
independently in that project's README **[doc]**.

- Granted **per developer account, on request**, at
  <https://developer.apple.com/contact/carplay/>.
- A free Apple ID cannot hold it. A paid account does not get it automatically.
- Neither the simulator nor a jailbroken device substitutes for it.

Because of this gate the entitlement is **left switched off** in the checked-in
project, so a clean clone builds and runs phone-only for anyone.

The consequence for design is section 5.

## 5. Degrade, do not fail

iOS instantiates whichever CarPlay scene the signing authorises:

| Signing | Scene iOS creates | What Vicetube shows in the car |
| --- | --- | --- |
| `carplay-audio` only | `CPTemplateApplicationScene` | native audio UI: browse, search, queue, now playing |
| `carplay-audio` + `carplay-video` | plain `UIWindowScene` | full native UI with video |

Both scene roles are declared in the same `Info.plist`. Whichever delegate
gets `willConnectTo` wins; the other is never instantiated. No runtime
sniffing, no private API, no guessing.

## 6. Streaming: HLS, not stream extraction

This is the finding that makes a *native* player possible without muxing.

`POST /youtubei/v1/player` with the **iOS client context** returns, for a VOD:

```
streamingData.hlsManifestUrl          <- combined audio+video, AVPlayer-ready
streamingData.adaptiveFormats[27]     <- separate, needs muxing
streamingData.expiresInSeconds        <- 21540 (~6 h)
```

Verified end to end:

```
master manifest  -> #EXTM3U, 17 variants, + audio renditions via EXT-X-MEDIA
variant playlist -> #EXT-X-PLAYLIST-TYPE:VOD, 38 segments
first segment    -> HTTP 200, 102648 bytes, Annex-B H.264
```

`AVPlayer(url: hlsManifestUrl)` therefore plays video **and** audio directly.
No `AVMutableComposition`, no ffmpeg, no DASH muxing.

For **audio-only** playback (the template route, and the phone's low-data
mode) the `adaptiveFormats` list is used directly. See §7.

The iOS client returns **direct URLs**: no `signatureCipher`, no `n` parameter.
Signature deciphering — historically the hardest part of this problem — is
not needed. Verified:

```
itag 251 audio/webm  url=DIRECT  n param: NO
itag 140 audio/mp4   url=DIRECT  n param: NO
```

## 7. Codec compatibility

AVPlayer does **not** play WebM/Opus. The adaptive audio list contains both:

```
itag 139  audio/mp4   AAC-LC  48 kbps
itag 140  audio/mp4   AAC-LC 128 kbps   <- default
itag 249  audio/webm  Opus   50 kbps
itag 250  audio/webm  Opus   70 kbps
itag 251  audio/webm  Opus  160 kbps
```

Selecting by highest bitrate picks **itag 251 and fails**. Selection must
filter to `audio/mp4` first, then order by bitrate. This is a correctness
requirement, encoded in `StreamSelector`.

Range requests are supported (`HTTP 206`, `Content-Range: bytes 0-1023/3449447`),
so seeking works.

## 8. Browsing: two clients, on purpose

The iOS client's `/search` returns chips plus a continuation token and **no
inline results**. The WEB client returns 16 inline results plus paging
continuations. Verified counts:

```
IOS     /search -> sectionListRenderer[2] = chipCloudRenderer + continuations, 0 results
WEB     /search -> 16 results inline, 6 continuation tokens
WEB     /search (continuation) -> 20 more results
```

So: **WEB client for search and browse, iOS client only for `/player`.**

## 9. Renderers are renamed constantly — parse by shape

Between clients and over time the same video arrives as different renderer
objects:

- `videoRenderer` — id at `videoId`, title at `title.runs[]`
- `playlistVideoRenderer` — id at `videoId`
- `lockupViewModel` — id at `contentId`, title at
  `metadata.lockupMetadataViewModel.title.content`, duration inside
  `thumbnailBadgeViewModel.text`

A parser keyed on renderer names breaks whenever YouTube renames one. The
extractor in `MediaExtractor.swift` instead recognises **structure** (an
11-character id plus a resolvable title) wherever it appears, and handles the
`lockupViewModel` shape explicitly. Verified yields:

```
search "lofi hip hop radio"        -> 14 items
search "boiler room dj set"        -> 19 items, durations parsed (1:11:45, 59:56)
browse VL PLlA3FyqOR5I_...         -> 86 items (all lockupViewModel)
```

## 10. Channel uploads: RSS beats renderer scraping

`browse` on a channel id returns the Home tab, whose video list is not
`videoRenderer`-shaped and is paginated opaquely. The channel's Atom feed is
stable, needs no auth, and parses cleanly:

```
https://www.youtube.com/feeds/videos.xml?channel_id=UC...
-> <entry> x15, <yt:videoId>, <title>, <published>
```

Verified: `WWE` channel -> 15 entries, newest first. Used for subscriptions.

---

## Sources

- <https://github.com/Avangelista/CarTube> — `CarTube.entitlements`, `Info.plist`,
  `CarPlaySceneDelegate.swift`, `CarPlayViewController.swift`
- <https://github.com/rPlayAI/cafari-lite> — `CarPlay.entitlements`, `Info.plist`,
  `CarPlaySceneDelegate.swift`, `README.md`
- <https://github.com/sa4hnd/YouDash> — `docs/ARCHITECTURE.md`,
  `docs/COMPATIBILITY.md`
- Live probes in `../../research/probes/` — InnerTube player/search/browse, HLS
  manifest, channel RSS (re-runnable; see `research/README.md`)

---

# Part II — Optimal technique (verified 2026-11-30)

Part I established *what* data exists. This part establishes which delivery
path is optimal for each content class, and it corrects two earlier readings.

## II.1 The client matrix decides everything

`/player` was called with five different client identities. Only one is
usable without a PO token or an account:

| Client | VOD | Live | Verdict |
|---|---|---|---|
| `IOS` 20.10.4 | OK, **HLS + 27 adaptive** | OK, 20 adaptive, **no HLS** | **usable** |
| `WEB` 2.2025 | `UNPLAYABLE` "page needs to be reloaded" | same | unusable for `/player` |
| `MWEB` | `UNPLAYABLE` | `UNPLAYABLE` | unusable |
| `TVHTML5_SIMPLY_EMBEDDED` | `ERROR` "YouTube is no longer supported in this app" | same | dead |
| `ANDROID_VR` 1.62 | OK, 26 adaptive, no HLS | `LOGIN_REQUIRED` "confirm you're not a bot" | unusable for live |
| `WEB_EMBEDDED_PLAYER` | `ERROR` "This video is unavailable" | same | dead |

The `IOS` client is the only identity that returns usable streams for both
classes, so it is the sole `/player` client. It returns **direct URLs with no
`n` parameter and no `signatureCipher`** — the query carries `lsig`/`lsparams`
(legacy signature, already applied) and `expire`, nothing that needs
de-obfuscation.

> Correction to Part I: two test IDs that returned `UNPLAYABLE` had simply
> ended — they were dead live recordings, not a client limitation. Live IS
> reachable on the `IOS` client.

## II.2 VOD → HLS, because the master muxes audio for us

Every `EXT-X-STREAM-INF` in the master manifest declares an audio group:

```
#EXT-X-STREAM-INF:BANDWIDTH=300694,CODECS="avc1.4D4015,mp4a.40.5",
  RESOLUTION=426x240,...,AUDIO="233",SUBTITLES="vtt"
```

All 7 `EXT-X-MEDIA` renditions are declared, and 100% of `STREAM-INF` rows
carry `AUDIO=`. So **one `AVPlayerItem` on `hlsManifestUrl` plays synchronised
video and audio** — no `AVMutableComposition`, no client-side DASH muxing, no
segment stitching. This is the single highest-leverage finding in the whole
investigation: it removes an entire subsystem.

## II.3 Live → audio-only, because HLS is not offered

For a live video the `IOS` client returns `isLive: true`, 14–20
`adaptiveFormats`, and **no `hlsManifestUrl`**. Live audio is still clean:

```
itag 139  audio/mp4  48 kbps
itag 140  audio/mp4  144 kbps   -> Range: bytes=0-511 answered HTTP 206
```

So live = audio-only playback from itag 140. In a car that is the correct
outcome anyway, and it keeps the app honest rather than pretending to render
video it cannot mux.

## II.4 The selection rule that actually matters

```
naive  max(bitrate) over all audio  ->  itag 251  audio/webm; codecs="opus"   AVPlayer: NO
filter mimeType hasPrefix audio/mp4 ->  itag 140  audio/mp4;  codecs="mp4a"   AVPlayer: YES
```

Sorting audio by bitrate alone selects Opus/WebM, which **AVPlayer cannot
play**. The pipeline MUST filter to `audio/mp4` *before* maxing on bitrate,
then prefer itag 140 and fall back to 139.

## II.5 Resulting architecture

| Concern | Technique | Why optimal |
|---|---|---|
| Search / browse | InnerTube `WEB` client, shape-agnostic recursive extractor | verified 14–19 items/page with continuation paging |
| Channel videos | Atom RSS feed | stable XML, no auth, 15 latest |
| Playlists | `/browse` on `VL<id>` | full 86-item list in one call |
| VOD playback | `AVPlayer` on `hlsManifestUrl` | A/V muxed server-side, one item, no deciphering |
| Live playback | `AVPlayer` on itag 140 `audio/mp4` | only path; HLS absent for live |
| CarPlay audio | `CPTemplateApplicationScene` + `CPListTemplate` + `CPNowPlayingTemplate` | works with `carplay-audio` alone |
| CarPlay video | raw `UIWindow` on `UIWindowSceneSessionRoleCarPlay` | needs `carplay-video`; degrades gracefully if absent |
| Thumbnails | `i.ytimg.com/vi/<id>/hqdefault.jpg` | deterministic, no API call |
