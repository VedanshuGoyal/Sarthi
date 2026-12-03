# Intro film

`intro.mp4` plays edge to edge behind the signed-out intro screen
(`MataliIntro`), muted, on loop. `intro_poster.jpg` is its first frame: shown
before the film is ready, if it can't play, and when the phone's "reduce
motion" setting is on.

| | |
|---|---|
| What | A night road, lane bars passing — generated artwork, no footage |
| Size | 720 × 1560, 30 fps, 10.8 s, seamless loop |
| Encoding | H.264 High, `yuv420p`, no audio track, `+faststart` |
| Source | `shared/tool/intro_film/` — `render.sh` rebuilds both files |

## Using real footage instead

Replace the two files; no code changes. Keep the top third dark and plain
(white text sits there) and the bottom edge dark (the button sits there).
From a phone clip:

```sh
ffmpeg -i clip.mp4 -an -t 12 -r 30 \
  -vf "scale=720:1560:force_original_aspect_ratio=increase,crop=720:1560" \
  -c:v libx264 -profile:v high -pix_fmt yuv420p -crf 24 -preset slow \
  -movflags +faststart intro.mp4
ffmpeg -i intro.mp4 -frames:v 1 -q:v 3 intro_poster.jpg
```

Keep `intro.mp4` under about 3.5 MB.
