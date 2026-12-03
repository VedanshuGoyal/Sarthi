#!/usr/bin/env bash
# Rebuilds intro.mp4, intro_poster.jpg, contact.png and seam.txt from scratch.
#
# Needs: bash, python3 (3.10+), ffmpeg + ffprobe with libx264. numpy and Pillow
# are installed into a private venv next to the outputs on first run.
#
#   ./render.sh                 full render into the parent directory
#   OUT=/some/dir ./render.sh   render somewhere else
#   SCALE=0.5 ./render.sh       quick half-size rough cut (intro_rough.mp4 only)
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${OUT:-$HERE/../../assets/intro}"
# Scratch files (the Python venv, the contact sheet, the seam report) stay out
# of the repo.
WORK="${WORK:-${TMPDIR:-/tmp}/matali-intro-film}"
mkdir -p "$OUT" "$WORK"
SCALE="${SCALE:-1}"
CRF="${CRF:-21}"
VENV="$WORK/venv"
PY="$VENV/bin/python"

if [ ! -x "$PY" ]; then
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install --quiet "numpy>=2,<3" "pillow>=10"
fi

eval "$("$PY" "$HERE/film.py" --scale "$SCALE" --info | tr ' ' '\n' | grep -E '^(size|fps|frames)=')"

X264="keyint=${fps}:min-keyint=${fps}:scenecut=0:open-gop=0:${X264_EXTRA:-aq-mode=3:aq-strength=0.9:psy-rd=1.0,0.15:deblock=-1,-1}"

encode() {  # $1 = output file
  "$PY" "$HERE/film.py" --raw --scale "$SCALE" |
    ffmpeg -hide_banner -loglevel warning -y \
      -f rawvideo -pix_fmt rgb24 -s "$size" -r "$fps" -i - \
      -vf "scale=in_range=pc:out_range=tv:out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int+bicubic,format=yuv420p" \
      -c:v libx264 -profile:v high -level 4.0 -preset veryslow -crf "$CRF" \
      -x264-params "$X264" \
      -color_primaries bt709 -color_trc bt709 -colorspace bt709 -color_range tv \
      -an -movflags +faststart "$1"
}

if [ "$SCALE" != "1" ]; then
  encode "$WORK/intro_rough.mp4"
  ls -l "$WORK/intro_rough.mp4"
  exit 0
fi

encode "$OUT/intro.mp4"

# poster = source frame 0 (same picture the film opens on)
"$PY" "$HERE/film.py" --still 0 "$OUT/intro_poster.jpg" --quality 85

# 12 evenly spaced frames from the encoded file
step=$((frames / 12))
ffmpeg -hide_banner -loglevel error -y -i "$OUT/intro.mp4" \
  -vf "select='not(mod(n\,${step}))',scale=360:-1:flags=lanczos,tile=6x2:padding=4:margin=4:color=0x000000" \
  -frames:v 1 -update 1 "$WORK/contact.png"

# loop seam check
"$PY" "$HERE/seam.py" "$OUT/intro.mp4" | tee "$WORK/seam.txt"

ls -l "$OUT/intro.mp4" "$OUT/intro_poster.jpg"
ffprobe -v error -select_streams v:0 \
  -show_entries stream=codec_name,profile,level,pix_fmt,width,height,r_frame_rate,nb_frames,bit_rate,color_range,color_space:format=duration,size,bit_rate \
  -of default=nw=1 "$OUT/intro.mp4"
