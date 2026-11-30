# Architecture

Vicetube is a YouTube client for iPhone whose audio experience is built for
CarPlay, and whose video experience works on the phone and — when the signing
profile allows it — on the head unit.

Everything here follows from two facts established in `docs/RESEARCH.md`:

1. **The public CarPlay framework has no video template.** A non-jailbroken app
   holding `com.apple.developer.carplay-audio` can only present a template
   hierarchy plus Now Playing.
2. **A plain `UIWindowScene` with the role `UIWindowSceneSessionRoleCarPlay` can
   draw arbitrary content**, but only when the profile also carries
   `com.apple.developer.carplay-video`.

So the app is *adaptive*: the same build is correct under either entitlement and
simply does more when it is allowed to.

---

## 1. Module map

```
Vicetube/
  App/
    VicetubeApp.swift          @main; activates the audio session
    AppEnvironment.swift       composition root (ObservableObject singleton)
  Core/
    Networking/HTTPClient.swift        actor over URLSession
    InnerTube/
      InnerTubeEndpoint.swift          RPC names + client identities
      InnerTubeClient.swift            search / browse / playlist / player
      StreamSelector.swift             /player response → PlaybackSource
      MediaExtractor.swift             shape-based harvesting
      RSSFeedClient.swift              channel uploads via Atom
      JSONValue.swift                  dynamic JSON tree
      Models.swift                     MediaItem, MediaPage, Playlist…
      InnerTubeError.swift
    Playback/
      PlaybackEngine.swift             the single AVPlayer authority
      Queue.swift                      cursor + ordering
      NowPlayingCenter.swift           MPNowPlayingInfoCenter / MPRemoteCommandCenter
      AudioSessionController.swift     category, policy, route helpers
    Library/
      LibraryStore.swift               JSON persistence
      LibraryModels.swift              Subscription, SavedPlaylist, RecentEntry
  CarPlay/
    CarPlaySceneDelegate.swift         template scene (audio UI)
    CarPlayCoordinator.swift           the list hierarchy
    CarVideoSceneDelegate.swift        raw window scene (video)
  UI/
    RootView.swift                     tabs + Listen (now playing)
    SearchView.swift                   scopes, paging, pinning
    LibraryView.swift                  subscriptions, playlists, recents
    VideoView.swift                    phone video + audio-only toggle
    VideoSurface.swift                 AVPlayerLayer host
    Components/MediaRow.swift
BuildSupport/
  Info.plist                           scene manifest, background audio
  Vicetube.entitlements                carplay-audio (shipped default)
  Vicetube+Video.entitlements          carplay-audio + carplay-video
docs/
```

## 2. The composition root

`AppEnvironment.shared` owns the only instances that matter:

* one `PlaybackEngine`
* one `LibraryStore`
* one `InnerTubeClient`, one `RSSFeedClient`
* one `CarPlayCoordinator` while a car is attached

Every consumer receives these through an initializer. Nothing constructs a
second client, because two `HTTPClient` actors would mean two redirect
delegates, two sessions and two sets of silently diverging behaviour.

`reconcileVideoPreference()` is the **single writer** of `engine.preferVideo`:

```swift
let wantsVideo = !prefersAudioOnly && (!AudioSessionController.isCarPlayRoute || hasCarDisplay)
```

The rule reads in one direction — video is requested only when something can
actually draw it and the user has not opted out — which is why the "Audio only"
toggle lives on the environment (`prefersAudioOnly`) and lets the engine restart
the current item exactly once when the effective decision flips. Without that
split the toggle and an audio-route change would fight over the same flag.

## 3. Playback

`PlaybackEngine` is a `@MainActor ObservableObject` class holding one `AVPlayer`.
Nothing else in the app touches `AVPlayer`.

It also owns the process's **single** `AVPlayerLayer` (`renderLayer`).
`AVPlayerLayer` can only belong to one superlayer, so the phone surface and the
CarPlay video window share it; whichever attached last owns the picture. That is
the correct behaviour — video appears where it is being watched — and it is done
explicitly in `PlayerLayerHostView.didMoveToWindow()` rather than by luck.

Two delivery paths, chosen in `StreamSelector`:

| Content | Source | Why |
|---|---|---|
| VOD | `streamingData.hlsManifestUrl` | Master manifest declares an audio group on every variant, so one `AVPlayerItem` carries video *and* audio. |
| Live | progressive `audio/mp4` (itag 140, else 139) | The iOS client returns no HLS manifest for live. |
| Audio-only mode | progressive `audio/mp4` | Same track; bandwidth and stability on cellular. |

The audio filter must run **before** ranking by bitrate: YouTube's
highest-bitrate audio is Opus in WebM (itag 249/250/251), which `AVPlayer`
cannot decode, so a naive `max(bitrate)` produces a silent failure.

Live re-resolves rather than streaming continuously. A live progressive URL is a
growing, rotating chunk list of unknown duration, so when
`AVPlayerItem.didPlayToEndTimeNotification` fires with `source.isLive` the engine
waits briefly and re-requests `/player` for a fresh URL. VOD uses the same
notification to hand off to `queue.nextForAutoAdvance()`.

## 4. Networking and parsing

`HTTPClient` is an actor over an *ephemeral* session. Two details are load-
bearing:

* `Accept-Encoding` advertises only `gzip, deflate`. Offering `br` makes YouTube
  reply with Brotli, which `URLSession` does not decode and the caller receives
  as unreadable bytes.
* A redirect delegate copies the original request's headers onto the new request,
  because `URLSession` strips them on cross-host redirects and the signed
  `googlevideo.com` fetch fails without them.

Two client identities are used, for reasons rather than taste
(`InnerTubeClientKind`):

* **`WEB`** for `/search`, `/browse`, `/playlist` — the iOS client's `/search`
  returns only chips plus a continuation token, with zero inline results.
* **`IOS`** for `/player` — `WEB`/`MWEB` answer `UNPLAYABLE` without a PO token,
  `TVHTML5` is retired, `ANDROID_VR` demands a login, and only `IOS` returns
  direct URLs with no `n` parameter and no `signatureCipher`. There is therefore
  **no signature deciphering in this codebase**.

`MediaExtractor` harvests by **shape, not renderer name**. YouTube renames
renderers continuously (`videoRenderer` → `lockupViewModel` → …), so anchoring on
names yields a silent empty list every time they ship. Instead any object
carrying a video-shaped id *and* a non-empty title is a row. Playlists get their
own pass because they have no video id.

## 5. CarPlay

Two delegates, two roles, one app:

* `CarPlaySceneDelegate` (`CPTemplateApplicationSceneSessionDelegate`) builds
  `CarPlayCoordinator`: Recently played, Subscriptions (each pushing that
  channel's Atom feed), Playlists (each pushing its items), plus a Now Playing
  bar button. **There is deliberately no search in the car** — third-party
  CarPlay apps are given no keyboard, so a text field would be a dead end. The
  empty state tells the user to search and subscribe on the phone.
* `CarVideoSceneDelegate` (`UIWindowSceneDelegate` on the raw CarPlay role) puts
  a `UIHostingController` in a plain `UIWindow` over the shared player layer.

Thumbnails are centre-cropped in **pixel** space (`cgImage` is unscaled, so a
rect built from `image.size` points would cut the wrong region on @2x/@3x) and
applied through `CPListItem.image`, which is the settable property — `CPListItem`
has no handler initializer, so every row is built and then wired.

Now Playing metadata comes from `MPNowPlayingInfoCenter`; transport comes from
`MPRemoteCommandCenter`, which is also what makes the steering wheel work. No
custom now-playing buttons are registered, so `CPNowPlayingTemplate` renders the
standard play/pause/next/previous set.

## 6. Library

One pretty-printed, ISO-8601 JSON document at
`Application Support/Vicetube/library.json`. The dataset is small and bounded, a
human-readable file is worth more than a query engine, and a corrupt file
decodes to an empty library instead of crashing.

The encoder and decoder **must** share their date strategy. When they disagreed,
every persisted `Date` failed to decode and the whole document silently reset on
each launch.

## 7. Invariants worth defending

1. One `AVPlayer`, one `AVPlayerLayer`, one audio session — process-wide.
2. `reconcileVideoPreference()` is the only writer of `engine.preferVideo`.
3. No `AVPlayer` reference outside `Core/Playback`.
4. Audio streams are filtered to `audio/mp4` before any ranking.
5. Parsing is shape-based; no code path asserts a renderer name.
6. Every consumer receives clients via injection from `AppEnvironment`.

## 8. Roadmap

* **Login** — subscriptions are local. Signing in would need OAuth device flow
  plus `SAPISID`-cookie auth; the current design deliberately avoids accounts.
* **Live re-resolution hardening** — signed live URLs can go stale or be
  rate-limited (an HTTP 403 that succeeded on retry was observed), so the reload
  path wants exponential backoff.
* **Chapters / SponsorBlock** — both are additional `/player` parsing, no new
  transport.
* **Downloads** — needs muxing for video; audio-only is a plain file write.
