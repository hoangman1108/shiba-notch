# ShibaNotch promo

The 72-second promo video in the main README, built with Remotion and `@remotion/three`. Every
panel and banner is a React component, so the video follows the app's UI without screenshots.

## Render

```bash
npm ci
npm run audio      # writes the music and sound effects to public/audio
npm run render     # out/shiba-notch-promo.mp4
npm run poster     # out/poster.png
npm run social     # ../docs/images/social-preview.png, 1280x640
```

`npm run studio` opens the Remotion editor for scrubbing the timeline.

The README copy is compressed for the web:

```bash
ffmpeg -i out/shiba-notch-promo.mp4 -c:v libx264 -crf 28 -preset slow -pix_fmt yuv420p \
  -c:a aac -b:a 128k -movflags +faststart ../docs/media/shiba-notch-promo.mp4
```

GitHub plays a README video inline only from a `user-attachments` URL, not from a file in the
repo. To replace it, attach the new file to a pull request, from the repo root:

```bash
gh pr edit <number> --attach docs/media/shiba-notch-promo.mp4
```

It adds the video to the end of the PR description. Copy that URL and put it on its own line in
the main README in place of the old one.

The social preview is the card a link to the repo shows. GitHub takes it only by hand: upload
`docs/images/social-preview.png` under Settings → General → Social preview.

## Layout

- `src/theme.ts`: scene timings on a 120 BPM grid. Change `SCENES` and the sound effect cues follow; pass the new length in seconds to the `audio` script for the music.
- `src/scenes/`: one file per scene.
- `src/notch-ui.tsx`, `src/panel-views.tsx`: the notch, tabs, rows and cards.
- `src/sound.tsx`: sound effect cues and the music ducking under them.
- `scripts/make_audio.py`: the synth for the music and effects, standard library only.
- `COPY.md`: launch post, changelog line and demo script.
