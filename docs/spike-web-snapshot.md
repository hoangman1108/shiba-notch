# Spike: localhost screenshots from the notch

Date: 2026-12-17. Question for phase 4 (Before/After): can a menu-bar app with no visible
window load `http://localhost:<port>/` in a `WKWebView`, wait until the page is drawn, take a
retina snapshot, and compute a "% changed" between two snapshots cheaply? What breaks it? No
app code was written; the probe was a throwaway Swift executable in the session scratchpad.

## Versions and test setup

- macOS 26.3.1, Xcode 26.6, Swift 6.3.3, Apple Silicon, two displays, both at backing scale 2.0.
- Probe: `NSApplication` with `.accessory` policy (as `LSUIElement` apps run), one `WKWebView`
  1280×800 pt, `websiteDataStore = .nonPersistent()`, a `WKUserScript` at document start that
  counts in-flight `fetch`/XHR, and `takeSnapshot(with: WKSnapshotConfiguration())`.
- Pages:
  - vite 6.4.6 serving `index.html`, a module script that changes the heading 800 ms after it
    runs.
  - `settle.html`, content that appears only through `requestAnimationFrame`, an
    `IntersectionObserver`, a CSS transition, and a `loading=lazy` image below the fold.
  - A node server for failure cases: 302 redirect, login redirect, HTTP Basic 401, 500, a
    request that never answers, a page that polls `fetch` every 300 ms, and a slow image.
- Run outside the Claude Code sandbox (WebKit's helper processes and localhost sockets).
- Proof levels: 2 = pointed at docs, 3 = walked, 4 = ran it.

## Summary

| Question | Answer | Proof |
| --- | --- | --- |
| Snapshot with no window at all | Works, but the page is `hidden`: rAF never fires, CSS transitions stall | 4 |
| Snapshot from a window that is visible to WebKit but not to the user | Works: alpha 0, `.screenSaver` level, `ignoresMouseEvents`, `canJoinAllSpaces` | 4 |
| Retina | 1280×800 pt → **2560×1600 px** on a 2× display, no extra config | 4 (1× display not tested) |
| Time per capture (visible window) | cold load median **93 ms** to `didFinish`; load + settle + snapshot median **724 ms** | 4 |
| `takeSnapshot` itself | 2–8 ms typical | 4 |
| % changed | CoreImage **4.5 ms**, plain Swift loop **6.4 ms** at 2560×1600 (warm) | 4 |
| Headless Chrome instead | 0.82–1.17 s per shot, matches WebKit within 0.03% | 4 |

## Visibility decides what gets drawn

`takeSnapshot` returns the page in every mode, but in a hidden page WebKit stops
`requestAnimationFrame` and the compositor. `settle.html` after 1.5 s:

| Host for the web view | `document.visibilityState` | rAF content | CSS transition | Covered by an opaque window |
| --- | --- | --- | --- | --- |
| No window | hidden, 0 rAF calls in 1 s | missing | stuck at start colour | n/a |
| Borderless window at (−20000, −20000) | hidden, 0 rAF calls | missing | stuck | n/a |
| Alpha-0 window below the desktop level, no Spaces flags | hidden, 0 rAF calls | not run on `settle.html` | not run | n/a |
| Alpha-0 window below the desktop level, with `canJoinAllSpaces`/`stationary` | visible | drawn | finished | **turns hidden** |
| Alpha-0 window, `.normal` level, on screen | visible, 31 rAF calls | drawn | finished | **turns hidden** |
| Alpha-0 window, `.screenSaver` level, `canJoinAllSpaces`/`stationary` | visible | drawn | finished | **stays visible** |

WebKit follows the window's occlusion state, and the two below-desktop runs show that state
is hard to predict from the window settings. The `.screenSaver` row is the only setup that
stayed visible with another window on top of it.

`IntersectionObserver` and the lazy image worked in every mode. `setTimeout(…, 100)` fired on
time in every mode. React, Framer Motion and most chart libraries draw through rAF, so the
no-window mode would capture half-drawn pages. The window is borderless, fully transparent and
ignores the mouse, so the user never sees it. Order it in only while a capture runs (under a
second) and order it out after.

## Waiting for the page to settle

The probe called the page idle when, for 500 ms, it saw no in-flight fetch/XHR, `readyState
== complete`, every `<img>` complete, `document.fonts.status == loaded`, and no new resource
timing entries.

- Not enough on its own. In the first run the snapshot taken after "idle" still showed the
  heading from before the 800 ms timer. Network idle says nothing about timers or rAF work.
- A page that polls every 300 ms was reported idle after 2.5 s in the hidden mode (likely
  WebKit slowing repeating timers in hidden pages, level 1). In the visible window it never
  went idle and hit the 5 s cap. So any dashboard or polling page costs the full cap per
  capture.
- `didFinish` already waits for images in the HTML. The slow image (2.5 s) delayed
  `didFinish` to 2.7 s, not the idle wait.

Proposed rule for the build (level 1, not run): network idle **and** no `MutationObserver`
records for 500 ms, with a 5 s cap. Snapshot at the cap anyway and mark it "may be incomplete".

## Timing

- Cold loads in the recommended visible window (new web view and data store each time, 9
  runs, vite already warm): `didFinish` median 93 ms (90–227). Load + settle (500 ms quiet) +
  snapshot median 724 ms, max 810 ms. The 500 ms quiet window is most of that. The same test
  in the hidden no-window mode gave 105 ms and 678 ms.
- Reusing one web view (hidden mode): load + settle (300 ms quiet) + snapshot 384–396 ms.
- The very first loads after starting vite took 0.6–6.6 s while vite compiled on demand. A
  Before capture at `UserPromptSubmit` can hit that. The 5 s cap covers it.
- Memory, small page, read mid-load: WebContent 33 MB RSS, GPU 30 MB, Networking 20 MB, in
  separate XPC processes. The probe process itself had a 154 MB `phys_footprint` at that
  point; part of that lands in ShibaNotch. A real Next app will cost more; drop the web view
  after each capture.

## Failure modes

| Case | What the delegate sees | Time | What to show |
| --- | --- | --- | --- |
| Server down (closed port) | `didFailProvisionalNavigation`, `NSURLErrorDomain -1004` | 34 ms | "Server not running", no capture |
| Server hangs | `-1001` timed out | `timeoutInterval` (4 s here) | "No response", no capture |
| 302 to another port | `didReceiveServerRedirect`, final URL `localhost:5173/`, status 200 | 76 ms | Capture; show the final URL in the header |
| Login redirect (`/login` → `/signin?next=/`) | redirect, then status 200 | 20 ms | Captures the sign-in page. Show the final path so the user sees why |
| HTTP Basic 401 | `didReceive challenge` (`NSURLAuthenticationMethodHTTPBasic`), rejected, then status 401 | 17 ms | Capture the error page, tag "401" |
| 500 | status 500 from `decidePolicyFor navigationResponse` | 10 ms | Capture, tag "500" |
| Pages behind a cookie session | the non-persistent store has no cookies, so every authenticated page shows its login (level 3) | | Say so in the UI. Sharing Safari's cookies is not possible |

## % changed and the Changes heatmap

Both methods compare two snapshots of the same size; a size change (window resize, 1× vs 2×
display) must be handled before diffing, by scaling to the smaller one.

- Plain Swift: draw both `CGImage`s into RGBA8 buffers, count pixels whose largest channel
  difference is above 24/255. 2560×1600: 6.4–7.4 ms warm, 25 ms first call.
- CoreImage: `CIDifferenceBlendMode` → `CIColorMatrix` (sum of channels) → `CIColorThreshold`
  (24/255) → `CIAreaAverage`, read one pixel. 4.3–4.5 ms warm. The first call costs 15–104 ms
  while `CIContext` warms up, so keep one context.
- Agreement: page vs a different page 4.25% (loop) vs 4.26% (CI). Heading text change 0.20% in
  both.
- The threshold image before `CIAreaAverage` is the Changes heatmap: tint it and composite it
  over the After image.
- vImage was not tried. Both measured methods are under 10 ms, so it would not change the plan.

## Headless Chrome comparison

`Google Chrome --headless --screenshot --window-size=1280,800 --force-device-scale-factor=2
--virtual-time-budget=2000` took 0.82–1.17 s per shot (a new browser process each time) and
produced 2560×1600. Its image differed from the visible-mode WebKit image by 0.03% (font
antialiasing). `--virtual-time-budget` runs timers ahead, which handles the late heading
without a settle rule. Playwright is installed in webapp but was not run (level 2). Chrome is
not on every Mac and costs a process per shot, so it is not worth a dependency.

## Recommendation

Build phase 4 captures on WebKit, in a `SnapshotService` on the main actor:

1. One capture window, created on demand: borderless, `alphaValue = 0`,
   `ignoresMouseEvents = true`, level `.screenSaver`, `collectionBehavior = [.canJoinAllSpaces,
   .stationary, .ignoresCycle]`, 1280×800 pt. Ordered in for the capture, ordered out after.
   Never capture with no window.
2. New `WKWebView` per capture, non-persistent data store, 4 s request timeout. Report
   `-1004`/`-1001` as "server not running" and skip the capture.
3. Settle: network idle and `MutationObserver` quiet for 500 ms, 5 s cap.
4. Keep status code and final URL with each PNG; show them in the Before/After header.
5. Diff with one shared `CIContext`; store the % and the heatmap with the pair.
6. Only capture when the port scanner (see `spike-servers.md`) shows a server for that
   session, using `localhost`.

Estimate: service, settle script and diff with tests about 1.5 days, before the Before/After UI.

Not proven yet: behaviour on a 1× display, with the screen locked or the display asleep, and
next to a full-screen app in its own Space (the `canJoinAllSpaces` flag should cover the last
one, level 2). Check those three while building.
