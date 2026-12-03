#!/usr/bin/env python3
"""Loop seam check: is last-frame -> first-frame as continuous as any other
consecutive pair?  Measured twice:

  1. on the ENCODED file (what the phone plays), luma PSNR of every
     consecutive pair, the wrap pair included;
  2. on the SOURCE render with grain switched off (grain is fresh every frame
     and would otherwise hide a motion discontinuity).

Usage: seam.py intro.mp4
"""
import subprocess
import sys

import numpy as np

import film


def psnr(a, b):
    mse = float(np.mean((a.astype(np.float32) - b.astype(np.float32)) ** 2))
    return 99.0 if mse == 0 else 10.0 * np.log10(255.0 ** 2 / mse)


def stats(name, vals, seam, extra=""):
    v = np.array(vals)
    print(f"{name}")
    print(f"  seam pair (last -> first)      : {seam:6.2f} dB")
    print(f"  other consecutive pairs (n={len(v)}) : mean {v.mean():6.2f}  median {np.median(v):6.2f}  "
          f"min {v.min():6.2f}  max {v.max():6.2f} dB")
    lower = int((v < seam).sum())
    print(f"  pairs that differ MORE than the seam: {lower} of {len(v)}{extra}")


def main():
    path = sys.argv[1]
    w, h, n = film.W, film.H, film.NFRAMES
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "gray", "-"],
        check=True, capture_output=True).stdout
    frames = np.frombuffer(raw, np.uint8).reshape(-1, h, w)
    assert len(frames) == n, f"expected {n} frames, decoded {len(frames)}"
    print(f"file: {path}")
    print(f"frames: {n}  ({n / film.FPS:.2f} s at {film.FPS} fps)\n")

    pairs = [psnr(frames[i], frames[i + 1]) for i in range(n - 1)]
    seam = psnr(frames[n - 1], frames[0])
    stats("1. encoded file, luma PSNR between consecutive frames", pairs, seam)
    gop = [pairs[i] for i in range(n - 1) if (i + 1) % film.FPS == 0]
    g = np.array(gop)
    print(f"  pairs crossing a keyframe (n={len(g)})  : mean {g.mean():6.2f}  min {g.min():6.2f}  max {g.max():6.2f} dB")
    print("  (the seam also crosses a keyframe, so that is the like-for-like row)\n")

    f = film.Film(1.0)

    def clean(i):
        return (film.to_srgb(f.render_linear(i)) * 255.0).astype(np.float32)

    prev = clean(0)
    first = prev
    src = []
    for i in range(1, n):
        cur = clean(i)
        src.append(psnr(prev, cur))
        prev = cur
    stats("2. source render, grain off, RGB PSNR between consecutive frames", src, psnr(prev, first))
    # frame n is defined to be frame 0 again; show the generator agrees
    wrap = float(np.abs(clean(n) - first).max())
    print(f"  max abs difference between frame {n} and frame 0 (0..255 scale): {wrap:.6f}")


if __name__ == "__main__":
    main()
