# ShibaNotch promo

The 55-second promo video in the main README, built with Remotion and `@remotion/three`. Every
panel and banner is a React component, so the video follows the app's UI without screenshots.

## Render

```bash
npm ci
npm run audio      # writes the music and sound effects to public/audio
npm run render     # out/shiba-notch-promo.mp4
npm run poster     # out/poster.png
```

`npm run studio` opens the Remotion editor for scrubbing the timeline.

The README copy is compressed for the web:

```bash
ffmpeg -i out/shiba-notch-promo.mp4 -c:v libx264 -crf 28 -preset slow -pix_fmt yuv420p \
  -c:a aac -b:a 128k -movflags +faststart ../docs/media/shiba-notch-promo.mp4
```

GitHub plays a README video inline only from a `user-attachments` URL, not from a file in the
repo. To replace it, drag `docs/media/shiba-notch-promo.mp4` into any GitHub comment box, copy
the URL it inserts and put it on its own line in the main README in place of the old one.

## Layout

- `src/theme.ts`: scene timings on a 120 BPM grid. Change `SCENES` and the sound effect cues follow; pass the new length in seconds to the `audio` script for the music.
- `src/scenes/`: one file per scene.
- `src/notch-ui.tsx`, `src/panel-views.tsx`: the notch, tabs, rows and cards.
- `src/sound.tsx`: sound effect cues and the music ducking under them.
- `scripts/make_audio.py`: the synth for the music and effects, standard library only.
- `COPY.md`: launch post, changelog line and demo script.
