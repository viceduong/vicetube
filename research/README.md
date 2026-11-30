# Research

Everything in `vicetube/docs/` was established empirically, not assumed. This
directory holds the two artefacts that make those claims re-checkable: the
probe scripts that produced them, and (locally, gitignored) the prior-art
source trees they were read against.

- `probes/` — Python 3 scripts, run with `python probes/<name>.py`.
  No dependencies beyond the standard library.
- `references/` — shallow clones of the open-source CarPlay video apps used as
  prior art. **Not committed** (see `.gitignore`); recreate with:

```sh
git clone --depth 1 https://github.com/Avangelista/CarTube      references/CarTube
git clone --depth 1 https://github.com/rPlayAI/cafari-lite      references/cafari-lite
git clone --depth 1 https://github.com/sa4hnd/YouDash           references/YouDash
```

## Probe index

### InnerTube client identity and envelope

| Script | Establishes |
|---|---|
| `innertube_probe.py` | Shared harness: public web key, `IOS` and `WEB` client contexts, POST helper. `/player` returns direct `adaptiveFormats` URLs. |
| `innertube_probe2.py` | The chosen audio URL really serves bytes: `206` on a `Range` request, `audio/mp4`, `ftypdash` body, `expiresInSeconds ≈ 21540`. Also shows the naive max-bitrate pick is `itag 251` (WebM/Opus, unplayable by AVPlayer) while the `audio/mp4` filter yields `itag 140`. |
| `probe_web.py` | The `IOS` `/search` response contains only chip clouds — no inline results — so search must use the `WEB` client while `/player` stays on `IOS`. |

### Search, filters, pagination

| Script | Establishes |
|---|---|
| `probe_params.py` | Effect of the `params` field: video / playlist / channel / live filters, as raw base64 vs percent-encoded. |
| `probe_params2.py` | Renderer census per filter — the videos filter yields `videoRenderer`, the channels filter yields `channelRenderer`, so filtering is server-side. |
| `probe_browse.py` | `WEB` `/browse` on a `UC…` channel id: 0 videos via the legacy renderer path, which is why channel lists use Atom RSS instead. |
| `probe_rss.py` | `feeds/videos.xml?channel_id=UC…` returns 15 entries, newest first, with `yt:videoId` — the channel-video transport. |

### Playlist extraction (the hard one)

| Script | Establishes |
|---|---|
| `probe_pl.py` … `probe_pl5.py` | Progressive search for the playlist item renderer. The legacy `playlistVideoRenderer` is gone; the current shape is `lockupViewModel` with `contentType == "LOCKUP_CONTENT_TYPE_PLAYLIST"`, `contentId` as the video id, and duration in a thumbnail badge. |
| `dump_keys.py` | Key-shape dumper used to find those paths without guessing. |

### The shape-agnostic extractor

| Script | Establishes |
|---|---|
| `generic_extract.py` | The rule the Swift extractor implements: find every object carrying a `videoId` **and** a title, whatever wrapper holds it, dedupe by id, preserve document order. |
| `extractor_final.py` | The finished prototype, ported to `MediaExtractor.swift`. Validated on three surfaces: search "lofi hip hop radio" → 14 items, "boiler room dj set" → 19 with durations, and an 86-item playlist. |
| `probe_verify.py` | The last three unknowns, all resolved: `params` accepts both raw and percent-encoded base64; the `UC…` channel id *is* reachable inside every item shape; the signed-stream expiry lives in the `expire` query item (or `expire/<unix>` path segment on `manifest.googlevideo.com`), not in `streamingData.expireAtMillis`. |

### HLS and live

| Script | Establishes |
|---|---|
| `hls_probe.py`, `hls_probe2.py` | `streamingData.hlsManifestUrl` exists for VOD on the `IOS` client and not for `ANDROID`; the master manifest declares 17 variants plus separate `EXT-X-MEDIA` audio renditions, a variant has 38 segments, and segment 1 is `200` `application/octet-stream` H.264 — so `AVPlayer` plays video + audio natively. |
| `live.py` … `live4.py` | The client matrix for live: only `IOS` plays live without a PO token or account, and it returns **no** `hlsManifestUrl` for live, so live is audio-only from `itag 140`. |
| `optimal.py` | The resulting decision table — per content class, which transport is optimal and why. |

## Standing caveats

- These scripts poke live YouTube endpoints. Results are a snapshot: the
  `IOS` client version, the response shapes and the renderer names all change
  without notice, and a script that failed yesterday may pass today.
- The API key embedded in the scripts is YouTube's public web key, present in
  every youtube.com page load. It is not a secret and not an account credential.
