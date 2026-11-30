# Build, packaging and signing

## Requirements

* **XcodeGen** (`brew install xcodegen`). `Vicetube.xcodeproj` is *generated*
  from `vicetube/project.yml` and is not committed — the YAML is the single
  source of truth for the project.
* Xcode 15 or later, only if you want to open/run it locally. It is **not**
  needed to produce an `.ipa`: CI builds on a macOS runner.
* iOS 15.0+ deployment target. The one iOS 16 view this app wanted
  (`ContentUnavailableView`) and the iOS 16 navigation container
  (`NavigationStack`) are replaced by `EmptyStateView` and `NavigationView`, so
  the app installs on every OS a CarPlay-capable phone can run.
* A paid Apple Developer account **with the CarPlay entitlements granted** for
  the sanctioned route. Request them at
  <https://developer.apple.com/contact/carplay/>. A free Apple ID cannot hold
  them. The TrollStore route below exists precisely because grants are gated.

## Generate the project

```
brew install xcodegen
cd vicetube
xcodegen generate            # writes Vicetube.xcodeproj
open Vicetube.xcodeproj
```

Then, to run from Xcode, set your team:

1. Select the `Vicetube` target → **Signing & Capabilities**.
2. Choose your team. `DEVELOPMENT_TEAM` is empty in `project.yml` on purpose —
   the repository is not tied to anyone's account.
3. Change `PRODUCT_BUNDLE_IDENTIFIER` (`app.vicetube.Vicetube`) to something
   your account owns.

Editing the generated project in Xcode is throwaway work: change
`project.yml` and regenerate. Nothing else needs Xcode.

## Build an IPA

`.github/workflows/ios-build.yml` runs on every push to `main`:

```bash
git push origin main
# → Actions → "iOS IPA" → artifact "Vicetube-ipa"
```

The artifact holds three files, all built from the same unsigned Debug app:

| File | Signing | Installs via |
|---|---|---|
| `Vicetube-unsigned.ipa` | none | Sideloadly / AltStore (signed with your Apple ID) |
| `Vicetube-trollstore-audio.ipa` | `ldid` + `carplay-audio` | TrollStore |
| `Vicetube-trollstore-video.ipa` | `ldid` + `carplay-audio` + `carplay-video` | TrollStore |

The unsigned build carries no entitlements at all, so CarPlay appears only if
your own provisioning profile has them. The `ldid` builds carry real
entitlements without any Apple-signed profile — that is how a head unit gets
video from an account Apple has not approved.

Local equivalent (needs macOS + Xcode):

```bash
cd vicetube
xcodegen generate
xcodebuild -project Vicetube.xcodeproj -scheme Vicetube \
  -destination 'generic/platform=iOS' -configuration Debug \
  -derivedDataPath build/DerivedData clean build \
  CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
APP=build/DerivedData/Build/Products/Debug-iphoneos/Vicetube.app
mkdir -p dist/Payload && cp -R "$APP" dist/Payload/
ditto -c -k --sequesterRsrc --keepParent dist/Payload dist/Vicetube-unsigned.ipa
```

Use `ditto`, not `zip`: the `.ipa` must keep the executable bit and symlinks.

To pull the newest CI build (or a specific run) onto any machine with Python 3
and a stored GitHub credential — no browser, no `gh` CLI:

```bash
git push origin main
python tools/ci/fetch_ipa.py --wait          # newest run on main
python tools/ci/fetch_ipa.py --run 46406642099 --logs
```

It extracts the `.ipa` files into `outputs/<short-sha>/` and writes a
`manifest.json` beside them: commit, run id, runner toolchain versions, and per
IPA the size, SHA-256, bundle id, `MinimumOSVersion`, background modes, scene
roles and which `com.apple.developer.carplay-*` claims are actually embedded in
the binary. That last field is the one to read before installing — it is the
difference between "CarPlay audio" and "no CarPlay at all".

## Install on a device

* **Sideloadly** (Windows/macOS) — drag the unsigned `.ipa`, enter an Apple ID,
  install over USB. Free Apple IDs re-sign every 7 days.
* **AltStore / SideStore** — same signing, with auto-refresh.
* **TrollStore** — installs the `ldid` builds without re-signing, so their
  CarPlay entitlements survive. Covers iOS 14.0–16.6.1 and 17.0; the app targets
  iOS 15.0, so a TrollStore install needs a device in that range (TrollStore
  itself stops at 17.0).

## CarPlay entitlements

Two files exist on purpose:

| File | Entitlements | Use |
|---|---|---|
| `BuildSupport/Vicetube.entitlements` | `com.apple.developer.carplay-audio` | shipped default |
| `BuildSupport/Vicetube+Video.entitlements` | `carplay-audio` + `carplay-video` | only after Apple grants video |

`CODE_SIGN_ENTITLEMENTS` in `project.yml` points at the audio-only file.
Switching to the video file before the entitlement exists in your provisioning
profile produces a build that installs but never appears on the head unit — the
failure is silent, which is why the default is the safe one. The CI
`trollstore-video` artifact is the exception: it is not profile-checked.

## What each entitlement buys

* **`carplay-audio` only** — `CarPlaySceneDelegate` activates and the head unit
  gets the template hierarchy: Recently played, Subscriptions, Playlists, Now
  Playing. Audio plays; video does not.
* **`carplay-audio` + `carplay-video`** — `CarVideoSceneDelegate` also activates,
  a drawable `UIWindowScene` arrives, and the shared player layer is rendered on
  the head unit. The template UI keeps driving transport.

No code changes are needed between the two. `AppEnvironment.hasCarDisplay` is set
by the video scene when it connects, and `reconcileVideoPreference()` decides
from there whether an HLS stream or an audio-only track is requested.

## Verifying a build without a car

* **Simulator** — the iPhone UI works, including search and playback. CarPlay
  scenes never connect.
* **Xcode CarPlay simulator** — *Window → Devices and Simulators → Simulator →
  External Displays* adds a CarPlay display; with the audio entitlement the
  template UI renders there.
* **Device** — connect to a CarPlay-equipped vehicle or a CarPlay head-unit
  simulator. If the app is missing from the head unit, the usual cause is a
  profile without `carplay-audio`.

## Common failures

| Symptom | Cause |
|---|---|
| `xcodegen: command not found` | `brew install xcodegen` — the `.xcodeproj` is generated, never committed. |
| App absent from the head unit | Profile lacks `carplay-audio`, or the bundle id changed without re-provisioning. |
| Head unit shows the app but no video | `carplay-video` not granted, or the audio-only entitlements file is still selected. |
| `codesign` / install refused on device | Unsigned CI build installed without Sideloadly/AltStore/TrollStore re-signing. |
| TrollStore refuses the `.ipa` | Device is outside TrollStore's 14.0–17.0 range (the app itself runs from iOS 15.0). |
| Playback silent, no error | A WebM/Opus audio track was selected. Filter to `audio/mp4` before ranking (see `StreamSelector`). |
| Search returns nothing | The `IOS` client was used for `/search`; it returns only chips. Use `WEB`. |
| `/player` returns `UNPLAYABLE` | The `WEB`/`MWEB` client was used; only `IOS` works without a PO token. |
| Library empty after relaunch | Encoder and decoder date strategies disagree — they must both be `.iso8601`. |
