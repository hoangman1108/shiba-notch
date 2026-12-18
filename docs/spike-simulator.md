# Spike: iOS Simulator mirror and controls

Date: 2026-12-17. Question for phase 8 (Simulator): which source gives ShibaNotch a live mirror
of the Simulator, ScreenCaptureKit (SCK) on the Simulator window or polling `xcrun simctl io
screenshot`? What does each cost, and which permissions does it need? Do `simctl listapps`,
`openurl`, `status_bar override` and the appearance toggle work as the controls bar needs? No
app code was written; the probes were throwaway Swift and shell in the session scratchpad.

## Versions and test setup

- macOS 26.3.1, Xcode 26.6, Swift 6.3.3, Apple Silicon, displays at scale 2.0.
- A new device `spike-r3` (iPhone 16, iOS 26.5) was created for the spike, because another
  session had an iPhone 16 (iOS 18.6) booted. Boot took 57 s. The device was shut down and
  deleted afterwards. The other device was only read (`listapps`, one SCK still), never changed.
- Simulator.app was started from its binary with `-CurrentDeviceUDID`. Safari on the device
  opened `http://localhost:5173/anim.html`, a square rotating once per second served by the
  host's vite. The simulator reached the host's `localhost`, including a server bound only to
  `[::1]`.
- Probe: `NSApplication` `.accessory`, `SCShareableContent` → the window owned by
  `com.apple.iphonesimulator` whose title is the device name → `SCContentFilter(
  desktopIndependentWindow:)`. Stream at 60, 30 and 15 fps caps for 5 s each, BGRA, cursor off.
  Plus `SCScreenshotManager.captureImage`.
- Run outside the Claude Code sandbox; inside it `simctl` cannot reach CoreSimulatorService.
- Proof levels: 2 = pointed at docs, 3 = walked, 4 = ran it.

## Summary

| Source | Frame rate | CPU | Image | Needs | Proof |
| --- | --- | --- | --- | --- | --- |
| SCK `SCStream` on the Simulator window | **47.9 fps** (60 cap), 29.4 (30 cap), 14.9 (15 cap) | probe 1.6% / 0.9% / 0.5%; WindowServer 30% → 64% (one sample, see below) | 894×1900: window size × 2, **includes title bar and bezel** | Screen Recording; window on screen | 4 |
| SCK `SCScreenshotManager.captureImage` | one shot in 74–82 ms (first 176–233 ms), 50 ms while hidden | not measured | same as above | Screen Recording | 4 |
| `simctl io <udid> screenshot` | PNG 1.27 s, JPEG 0.87 s per shot (**about 1 fps**) | 0.28 s cpu per shot in `simctl`, so about 28% of a core when polled back to back; 0.21 s in simulator helpers for 5 shots | **1179×2556 native**, screen only, no bezel | nothing | 4 |

## SCK details

Window title. The Simulator window's `SCWindow.title` is the device name (`spike-r3`,
`iPhone 16`); the iOS version is drawn inside the title bar. Match booted devices from
`simctl list devices booted -j` to windows by name. Two devices with the same name are
ambiguous; rename or pick by the frame of the focused window.

The frame includes Simulator's own title bar (home, screenshot and rotate buttons) and the
device bezel. For the mirror, crop with `SCStreamConfiguration.sourceRect`. How to compute the
screen rect from the window (bezel sizes differ per device) is **unproven**. A fixed inset per
device family is the likely answer.

Window states, 30 fps cap, 4 s each:

| Simulator window | Stream frames | `captureImage` |
| --- | --- | --- |
| On screen | 29.3 fps | works |
| Covered by another (opaque, floating) window | 28.7–29.2 fps | works |
| App hidden (⌘H via `NSRunningApplication.hide()`; `isHidden=true`) | **0** | **works**, 10/10 in 50 ms each, and frames 0.5 s apart differ, so it shows live content |
| Off-screen window (`isOnScreen=false`, window layer 8; cause not identified) | **0** | works, showed current content |
| Minimized | not tested | not tested (level 1) |

So a stream alone goes blank whenever the Simulator window is off screen (hidden, and likely
minimized or on another Space). Polling
`captureImage` keeps a usable picture at up to ~15 fps in those states.

CPU. The probe's own CPU stays under 2%. The cost lands in WindowServer: in one 14 s sample
covering the stream runs, WindowServer went from a 30% baseline to 64%. The baseline already
included the animating simulator, and the sample mixed the 60, 30 and 15 fps runs, so read it
as "tens of percent at high frame rates", not a precise figure. Simulator.app's own CPU did not
change (2.5% before and during).

Permission. SCK needs Screen Recording (System Settings → Privacy & Security → Screen &
System Audio Recording). In this spike `CGPreflightScreenCaptureAccess()` returned true because
the probe ran as a child of the Claude app, which already holds that grant. ShibaNotch needs its
own grant (level 2). Ask with `CGRequestScreenCaptureAccess()` the first time the Simulator tab
opens. `bundle-app.sh`'s stable signing identity keeps the grant across rebuilds. Recent macOS
versions can ask the user to confirm screen recording again after some time (level 1, not seen
here); handle a revoked grant by falling back to `simctl`.

## `simctl` controls

All run against the booted `spike-r3`, results checked in a screenshot.

| Command | Time | Result | Proof |
| --- | --- | --- | --- |
| `simctl listapps <udid>` | 0.48 s | plist of 25 apps; each has `ApplicationType` (`System`/`User`), `CFBundleDisplayName`, `CFBundleIdentifier`, `Path`. A fresh device has 0 `User` apps. The other booted device listed 3 `User` apps (read only). Filter on `ApplicationType == "User"` for "Your apps" | 4 |
| `simctl openurl <udid> https://example.com` | 1.9 s | exit 0, Safari opened the page | 4 |
| `simctl openurl <udid> http://localhost:5173/anim.html` | ~2 s | exit 0, host's vite page rendered | 4 |
| `simctl openurl <udid> myapp://nothing` (no handler) | | exit **115**, `LSApplicationWorkspaceErrorDomain` 115, "failed to open". Show "No app handles myapp://" | 4 |
| `simctl status_bar <udid> override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3` | 0.7 s | status bar shows 09:41, full battery charging, full bars | 4 |
| `simctl status_bar <udid> clear` | | not run | 2 |
| `simctl ui <udid> appearance` / `appearance dark` | read instant, set 2.0 s | read back `light`, then `dark`; Safari redrew dark | 4 |

These commands change a device other sessions or Xcode runs may be using. The controls bar
should act only on the device shown in the mirror, and the clock override should stay until
shiba clears it (how long it lasts across a simulator reboot was not checked).

## Recommendation

1. **Mirror: SCK stream, with `captureImage` polling as the fallback.** Stream at a 30 fps cap
   while the Simulator tab is visible, 0 when it isn't. When the stream stops delivering
   complete frames (Simulator hidden, other Space), switch to `captureImage` every 100 ms and
   back when the window is on screen again. Crop the bezel with `sourceRect`.
2. **Before/After stills for the simulator: `simctl io screenshot --type=png`.** Native
   resolution, no bezel, no permission, and one second per shot is fine for two stills per turn.
3. **No Screen Recording grant:** the mirror falls back to `simctl io` JPEG every 2 s (about
   14% of a core), labelled "Low frame rate · Allow screen recording for live view".
4. **Controls bar:** `openurl` (deep link field), `listapps` filtered to `User`, `status_bar
   override --time 9:41 …` / `clear`, `ui appearance light|dark`. Run them off the main actor;
   they take 0.5–2 s each.

Estimate: mirror with fallback and crop 1.5–2 days; controls bar and app list 1 day.

Not proven yet: the bezel crop rect, the minimized-window case, WindowServer cost at 15 vs
30 fps measured separately, the CPU cost of polling `captureImage` every 100 ms, and the
Screen Recording prompt flow for ShibaNotch's own bundle.

## Bezel crop (phase 8, 2026-12-18)

Measured on an iPhone 17e (iOS 26.5) window of 452×950 pt: the screen sits at (31, 84) pt, 390×844
pt, below a 52 pt toolbar and inside the bezel. Rather than a fixed inset per device family, the
app finds the rect at run time (`ScreenLocator`): a `simctl io screenshot` is matched against a
capture of the window over every horizontally centered rect with the screen's aspect. On real
captures it returns (32, 84–86) 388×841, a point or two inside the screen edge, in about 0.8 s in
a debug build. The match needs a screen that holds still during the ~1 s screenshot: one taken
while Simulator was opening cropped 22 pt too low, so the window is captured before and after the
screenshot, a match is used only when both agree, and the result is kept per device and window
size (proof level 4).

Without a Simulator window (device booted headless, or Simulator quit), the mirror falls back to
`simctl` JPEG stills every 2 s, which works with no permission (level 4). The Screen Recording
prompt for the installed bundle is still unproven: the checks ran as a child of an app that
already held the grant.
