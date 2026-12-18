# shiba-notch

### Keep the README in step with the UI

A change anyone can see in the app (a view, a sprite, a tab, a banner, copy) also updates
`README.md` in the same PR: the prose and alt text that describe it, and the images in
`docs/images`. The README is the app's storefront; it drifts silently when this is skipped.

- Re-render images with `scripts/readme-shots.sh` (run it outside the sandbox). It rewrites
  every image, so keep only the ones the change affects and `git checkout` the rest: the others
  come back with byte-level noise and no visible difference.
- A new sprite gets a cell in the "Meet the cast" tables; the script writes its GIF as
  `docs/images/sprite-<name>.gif`.

### Announce UI changes in What's new

A PR that changes what the app shows (a view, a sprite, a tab, a banner, copy) adds a line to
`Sources/NotchCore/Changelog.swift`, on today's date at the top, with its PR number. A fix,
speed-up, shortcut or agent-side feature with no UI change gets no line.

Attach `.sprite(...)` for a new sprite, or `.screenshot("panel-….png")` when a README image shows
the change; `scripts/bundle-app.sh` copies `docs/images/{panel,banner}-*.png` into the app, and
`ChangelogTests` fails on a name it would not copy.
