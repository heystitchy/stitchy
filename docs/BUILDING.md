# Building Stitchy

## Requirements

- macOS 14 Sonoma or later (developed and tested on macOS 26.5, Apple silicon)
- Swift 6 toolchain with the macOS 26 SDK: Xcode 26 or matching Command Line Tools (`xcode-select --install`)

## Build and run

```bash
Scripts/build-app.sh            # release build -> build/Stitchy.app
open build/Stitchy.app
```

```bash
Scripts/build-app.sh --install  # also copies to ~/Applications
Scripts/build-app.sh --debug    # debug configuration
Scripts/test.sh                 # unit + integration tests (Swift Testing)
swift -O Scripts/make-icon.swift   # regenerate the app icon
```

**Xcode:** open `Package.swift` to browse, edit and debug. Notifications,
camera, calendar and launch-at-login need a real app bundle, so run the `.app`
from `build-app.sh`.

**Signing and permissions:** macOS ties privacy permissions (Calendar,
Automation for Notes/Music, Camera, Downloads, Bluetooth) to the app's
*designated requirement*. An ad-hoc signature's default requirement is the exact
binary hash, so every rebuild looked like a new app and every permission was
forgotten. `build-app.sh` now signs ad-hoc builds with
`designated => identifier "app.stitchy.Stitchy"`, so permissions survive
rebuilds. You re-approve once after this change. Trade-off: macOS then trusts
any app claiming that identifier; for real protection sign with an Apple
Development certificate via `STITCHY_SIGN_IDENTITY`. The first launch of a
freshly signed build can take a few seconds while macOS verifies it.

```bash
STITCHY_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" Scripts/build-app.sh --install
```


## DMG

```bash
Scripts/make-dmg.sh             # build/dist/Stitchy-<version>-arm64.dmg and .sha256
```

See [CI, nightly builds and releases](RELEASING.md) for the options, CI, nightly
builds and publishing releases.

## App icon

The logo is a soft white character on a dark charcoal tile with a navy rim,
one arm up over its brow as if shading its eyes, one eye shut and one open, a
little ear on its right. `Scripts/make-icon.swift` holds its outlines as SVG path
data, traced from the drawn logo, and draws them with Core Graphics for the PNGs
and the `.icns` and as an animated SVG.

```bash
swift -O Scripts/make-icon.swift              # AppIcon.icns, docs/icon.png and everything in docs/logo
swift -O Scripts/make-icon.swift /tmp/icons   # preview only: PNGs at 1024, 64, 32 and 16 px and the SVG
```

Outputs in `docs/logo/`:

- `stitchy-icon-1024.png`: the still icon.
- `stitchy-icon-animated.svg`: an 8-second CSS loop. The character leans to look
  left, crouches and hops, lands with a squash, leans to look right and settles,
  its face turning with it; the open eye blinks and the ear flicks on landing.
  Everything stays still under reduced motion.

The flat marks, `stitchy-mark.svg` (colour) and `stitchy-mark-mono.svg`
(black), are hand-written SVGs.

## Debugging


```bash
log stream --predicate 'subsystem == "app.stitchy.Stitchy"' --level info
.build/arm64-apple-macosx/release/Stitchy --snapshots /tmp/stitchy-snaps   # render states to PNG
STITCHY_REAL_USAGE=1 Scripts/test.sh --filter realLogs                    # usage scan on real logs
```

Developer flags:

```bash
open -n build/Stitchy.app --args --preview-lockscreen          # lock screen player on the desktop
open -n build/Stitchy.app --args --preview-lockscreen lyrics   # with the lyrics panel
```
