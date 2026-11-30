# Vicetube

A native iOS YouTube client written in SwiftUI whose playback is driven end to
end by the YouTube **InnerTube** API — search, browse, playlists, subscriptions
and stream resolution are all done in-process against the same endpoints the
YouTube web and iOS clients use. No web view, no embedded player, no
third-party YouTube SDK.

It is built around one question: *can a non-jailbroken app get YouTube audio
(and, with Apple's CarPlay video entitlement, video) onto a car head unit?*
The answer is yes, with two distinct routes — see `vicetube/docs/RESEARCH.md`.

## Layout

```
vicetube/                Xcode project (iOS 17+, Swift 5, no external deps)
  Vicetube/App/          composition root + @main
  Vicetube/Core/         networking, InnerTube, playback, library
  Vicetube/CarPlay/      template scene (audio) + raw-window scene (video)
  Vicetube/UI/           SwiftUI screens
  BuildSupport/          Info.plist + entitlements (two variants)
  docs/                  ARCHITECTURE.md, BUILD.md, RESEARCH.md
research/
  probes/                live InnerTube / HLS / RSS probe scripts (re-runnable)
  README.md              what each probe established
```

## What it does

- **Search** — videos, live, and playlists, with continuation paging.
- **Browse** — playlists (`VL<id>`) and channel feeds (Atom RSS).
- **Playback** — VOD via YouTube's `hlsManifestUrl` (video + audio already
  muxed server-side, one `AVPlayerItem`, no deciphering); audio-only via the
  `itag 140` `audio/mp4` track. Live is audio-only because YouTube does not
  offer HLS for live on the iOS client.
- **CarPlay, audio route** — `CPTemplateApplicationScene` with
  `CPListTemplate` browsing (recent, subscriptions, playlists) and
  `CPNowPlayingTemplate` control. Works with `com.apple.developer.carplay-audio`
  alone.
- **CarPlay, video route** — a raw `UIWindow` on
  `UIWindowSceneSessionRoleCarPlay`, which is how CarTube and cafari-lite draw
  arbitrary content on the head unit. Requires
  `com.apple.developer.carplay-video` as well; without it the app degrades to
  the audio route silently.
- **Library** — subscriptions, pinned playlists and recently played, persisted
  as ISO-8601 JSON.

## Requirements

- Xcode 16 or newer (the project uses `objectVersion 77` synchronized folders).
- iOS 17+ device. CarPlay functionality requires a paid Apple Developer
  account with the CarPlay entitlements granted — request them at
  <https://developer.apple.com/contact/carplay/>.
- Your own signing team: `DEVELOPMENT_TEAM` is intentionally empty.

See `vicetube/docs/BUILD.md` for build steps, the two entitlements files, and a
table of common failures.

## Legal

Vicetube is an unofficial client. It uses YouTube's private InnerTube endpoints,
which are undocumented and may change without notice, and doing so may violate
YouTube's Terms of Service. It is provided for personal, educational use; you
are responsible for how you run it.
