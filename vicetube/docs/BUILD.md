# Build and signing

## Requirements

* Xcode 16 or later (the project uses `objectVersion 77` and a synchronized
  folder group, so Xcode 16+ is required — Xcode 15 cannot open it).
* iOS 17.0+ deployment target.
* A paid Apple Developer account for anything CarPlay-related. A free Apple ID
  cannot hold the entitlements and the app will simply never appear on a head
  unit.

## Open and run

```
open vicetube/Vicetube.xcodeproj
```

Then set your team:

1. Select the `Vicetube` target → **Signing & Capabilities**.
2. Choose your team. `DEVELOPMENT_TEAM` is intentionally empty in the checked-in
   project — the project is not tied to anyone's account.
3. Change `PRODUCT_BUNDLE_IDENTIFIER` from `app.vicetube.Vicetube` to something
   your account owns.

The app builds and runs on iPhone with no CarPlay entitlement at all: the phone
experience (search, library, video) does not depend on one.

## CarPlay entitlements

Two files exist on purpose:

| File | Entitlements | Use |
|---|---|---|
| `BuildSupport/Vicetube.entitlements` | `com.apple.developer.carplay-audio` | shipped default |
| `BuildSupport/Vicetube+Video.entitlements` | `carplay-audio` + `carplay-video` | only after Apple grants video |

`CODE_SIGN_ENTITLEMENTS` points at the audio-only file. Switching to the video
file before the entitlement exists in your provisioning profile produces a build
that installs but never appears on the head unit — the failure is silent, which
is why the default is the safe one.

To request the entitlements, use Apple's form:
<https://developer.apple.com/contact/carplay/>. Grants are per developer account,
not per app, and are not automatic with a paid account.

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
| App absent from the head unit | Profile lacks `carplay-audio`, or the bundle id changed without re-provisioning. |
| Head unit shows the app but no video | `carplay-video` not granted, or the audio-only entitlements file is still selected. |
| Playback silent, no error | A WebM/Opus audio track was selected. Filter to `audio/mp4` before ranking (see `StreamSelector`). |
| Search returns nothing | The `IOS` client was used for `/search`; it returns only chips. Use `WEB`. |
| `/player` returns `UNPLAYABLE` | The `WEB`/`MWEB` client was used; only `IOS` works without a PO token. |
| Library empty after relaunch | Encoder and decoder date strategies disagree — they must both be `.iso8601`. |
