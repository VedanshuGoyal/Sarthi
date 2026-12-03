#!/usr/bin/env python3
"""Matali intro film: a calm night drive, rendered procedurally.

Every frame is a pure function of its frame number (no wall-clock time, fixed
seeds), and every moving element is periodic in the loop length, so the film
loops seamlessly.

  film.py --raw            write all frames as raw rgb24 to stdout (pipe to ffmpeg)
  film.py --still 0 a.png  write one source frame as an image
  film.py --info           print the loop / frame parameters

Dependencies: python3, numpy, Pillow (stills only).
"""
import argparse
import math
import os
import sys
from multiprocessing import Pool

import numpy as np

# ----------------------------------------------------------------------------
# Format
# ----------------------------------------------------------------------------
W, H, FPS = 720, 1560, 30
NFRAMES = 324                    # 10.8 s loop

# ----------------------------------------------------------------------------
# World (metres). One loop = the car travels exactly LOOP_M, and everything in
# the world repeats with a period that divides LOOP_M.
# ----------------------------------------------------------------------------
SPEED = 40.0 / 3.6               # 40 km/h
LOOP_M = SPEED * NFRAMES / FPS   # 120 m
N_BARS = 8                       # lane bars passed per loop
PERIOD = LOOP_M / N_BARS         # 15 m bar-to-bar
BAR_LEN = 6.2                    # bar length
BAR_W = 0.25                     # bar width
BAR_CAP = 0.60                   # length of the rounded end (world z)
BAR_RX = 0.75                    # corner radius across, as a fraction of half-width
SHUTTER = 0.5                    # 180 degree shutter
ROAD_HALF = 3.5                  # half width of the carriageway (edge line sits here)

# ----------------------------------------------------------------------------
# Camera
# ----------------------------------------------------------------------------
FOCAL = 1920.0                   # px at full resolution (long lens, calm)
CAM_H = 1.7                      # eye height
VP_Y = 0.445                     # vanishing point, fraction of frame height
CAM_X0 = -0.10                   # rest position left of the centre line
FOCUS_M = 13.0                   # focus distance
DOF_PX = 2.4                     # far-field blur of the road, px at full res

# ----------------------------------------------------------------------------
# Palette (sRGB)
# ----------------------------------------------------------------------------
NAVY = (0x0B, 0x22, 0x39)
INK = (0x06, 0x13, 0x21)
SIGNAL = (0x2A, 0x93, 0xBE)
PAINT = (0xEC, 0xF2, 0xF6)
AMBER = (0xFF, 0xC0, 0x7A)
COOL = (0xD4, 0xE8, 0xF4)

GRAIN = float(os.environ.get("FILM_GRAIN", 0.0075))      # grain sigma, in 0..1 display units
GRAIN_SOFT = int(os.environ.get("FILM_GRAIN_SOFT", 1))    # 1-2-1 smoothing passes on the grain
SEED = 20261203


def lin(c):
    c = np.asarray(c, np.float64) / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4).astype(np.float32)


def to_srgb(x):
    x = np.clip(x, 0.0, 1.0)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(x, 1 / 2.4) - 0.055)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# ----------------------------------------------------------------------------
# Tileable road-surface noise with a pre-blurred stack along the travel axis.
# Level k is the surface blurred along z by a box of width widths[k]; the
# renderer picks the level from (motion blur + pixel footprint), so the surface
# is motion-blurred and anti-aliased analytically.
# ----------------------------------------------------------------------------
class NoiseStack:
    def __init__(self, nx, nz, dx, dz, wavelength, spread, stretch, w0, levels, seed):
        rs = np.random.RandomState(seed)
        white = rs.standard_normal((nz, nx))
        F = np.fft.rfft2(white)
        kz = np.fft.fftfreq(nz, d=dz)[:, None]
        kx = np.fft.rfftfreq(nx, d=dx)[None, :]
        k = np.sqrt(kx ** 2 + (kz * stretch) ** 2)
        k[0, 0] = 1e-9
        band = np.exp(-0.5 * ((np.log(k) - math.log(1.0 / wavelength)) / spread) ** 2)
        band[0, 0] = 0.0
        base = F * band
        ref = np.fft.irfft2(base, s=(nz, nx)).std()
        self.widths = [w0 * 2.0 ** i for i in range(levels)]
        stack = []
        for bw in self.widths:
            sig = bw / math.sqrt(12.0)
            g = np.exp(-2.0 * math.pi ** 2 * sig ** 2 * kz ** 2)
            stack.append(np.fft.irfft2(base * g, s=(nz, nx)) / ref)
        self.stack = np.stack(stack).astype(np.float32)
        self.nx, self.nz, self.dx, self.dz, self.w0 = nx, nz, dx, dz, w0
        self.levels = levels

    def sample(self, X, Z, blur):
        """Bilinear in x/z, linear between blur levels. blur = box width in m."""
        lam = np.log2(np.maximum(blur, self.w0) / self.w0)
        fade = np.clip(self.levels - lam, 0.0, 1.0)
        lam = np.clip(lam, 0.0, self.levels - 1.0)
        l0 = np.minimum(lam.astype(np.int32), self.levels - 1)
        l1 = np.minimum(l0 + 1, self.levels - 1)
        al = lam - l0
        fx = X / self.dx
        fz = Z / self.dz
        ix = np.floor(fx).astype(np.int32)
        iz = np.floor(fz).astype(np.int32)
        ax = fx - ix
        az = fz - iz
        ix0 = ix % self.nx
        ix1 = (ix + 1) % self.nx
        iz0 = iz % self.nz
        iz1 = (iz + 1) % self.nz
        s = self.stack

        def bil(l):
            return ((s[l, iz0, ix0] * (1 - ax) + s[l, iz0, ix1] * ax) * (1 - az)
                    + (s[l, iz1, ix0] * (1 - ax) + s[l, iz1, ix1] * ax) * az)

        return (bil(l0) * (1 - al) + bil(l1) * al) * fade


# ----------------------------------------------------------------------------
# City lights: a handful of sources, each repeated every LOOP_M down the road.
# (x across, y above the eye line, z along the road, colour, strength, size)
# ----------------------------------------------------------------------------
def make_lights():
    sig, pale, cool, amb = lin(SIGNAL), lin((0x6F, 0xB8, 0xD8)), lin(COOL), lin((0xFF, 0xA0, 0x48))
    return [
        (-8.5, 0.7, 10.0, sig, 1.00, 1.25),
        (-21.0, 2.7, 31.0, cool, 0.55, 0.55),
        (-30.0, 1.2, 84.0, pale, 0.70, 1.60),
        (7.5, -0.5, 49.0, sig, 0.90, 0.90),
        (19.0, 2.4, 66.0, amb, 0.45, 0.62),
        (27.0, 0.9, 108.0, sig, 0.80, 1.45),
    ]


# Streetlight pools on the road surface: (x, z, strength)
POOLS = [(-1.7, 34.0, 1.0), (1.9, 99.0, 0.85)]


class Film:
    def __init__(self, scale=1.0):
        self.scale = scale
        self.w = int(round(W * scale))
        self.h = int(round(H * scale))
        self.f = FOCAL * scale
        self.cx = self.w / 2.0
        self.cy = self.h * VP_Y
        w, h = self.w, self.h

        xs = (np.arange(w, dtype=np.float32) + 0.5)
        ys = (np.arange(h, dtype=np.float32) + 0.5)
        self.U = ((xs - self.cx) / self.f)[None, :]
        self.V = (-(ys - self.cy) / self.f)[:, None]
        xn = (xs / w)[None, :]
        yn = (ys / h)[:, None]

        # -- static backdrop: navy falling to ink at the edges and the top
        navy, ink = lin(NAVY), lin(INK)
        r = np.sqrt(((xn - 0.5) / 0.66) ** 2 + ((yn - 0.56) / 0.66) ** 2)
        v = smooth(0.30, 1.15, r)
        v = np.clip(v + 0.55 * smooth(0.46, 0.0, yn), 0.0, 1.0)
        v[...] *= (1.0 - 0.75 * smooth(0.80, 0.98, yn) * (1 - smooth(0.25, 0.5, np.abs(xn - 0.5))))
        self.backdrop = (navy[None, None, :] * (1 - v[..., None]) + ink[None, None, :] * v[..., None]).astype(np.float32)

        # -- screen-space light mask: lens vignette x bottom fade (button zone)
        vig = 1.0 / (1.0 + 1.15 * (((xn - 0.5) / 0.60) ** 2 + ((yn - 0.52) / 0.95) ** 2))
        bottom = (1.0 - smooth(0.655, 0.840, yn)) ** 2.2
        self.lightmask = (vig * bottom).astype(np.float32)
        # -- lights stay out of the headline zone
        self.quiet = smooth(0.365, 0.425, yn).astype(np.float32) * np.ones((1, w), np.float32)

        # road rows actually worth shading
        self.row0 = max(0, int(self.cy - 330 * scale))
        self.row1 = min(h, int(h * 0.85) + 1)

        blur0 = SPEED * SHUTTER / FPS
        self.blur0 = blur0
        self.fine = NoiseStack(1024, 600, 0.005, 0.05, 0.022, 0.5, 1.0, blur0, 7, SEED + 1)
        self.coarse = NoiseStack(256, 480, 0.05, 0.25, 0.55, 0.6, 0.02, 0.25, 8, SEED + 2)
        self.lights = make_lights()

        self.c_signal = lin(SIGNAL)
        self.c_paint = lin(PAINT)
        self.c_road = np.array([0.50, 0.74, 1.00], np.float32)     # lit asphalt tint
        self.c_pool = lin((0x9C, 0xD2, 0xEA))

    # ------------------------------------------------------------------
    def camera(self, n):
        ph = 2.0 * math.pi * (n % NFRAMES) / NFRAMES
        s, c = math.sin, math.cos
        cam_z = LOOP_M * (n % NFRAMES) / NFRAMES
        cam_x = CAM_X0 + 0.085 * s(ph + 0.6) + 0.030 * s(2 * ph + 2.1)
        yaw = math.radians(0.20) * s(ph + 2.4) + math.radians(0.07) * s(3 * ph + 0.3)
        pitch = math.radians(0.11) * s(2 * ph + 1.0) + math.radians(0.05) * s(3 * ph + 4.0)
        roll = math.radians(0.28) * s(ph + 4.4) + math.radians(0.08) * s(2 * ph + 0.9)
        return cam_z, cam_x, yaw, pitch, roll

    # ------------------------------------------------------------------
    def bars(self, X, Zw, fx, fz):
        """Coverage of the lane bars at road point (X, Zw), with motion blur
        (box of the shutter travel) and the pixel footprint integrated
        analytically along z, and a few taps across x."""
        hw = BAR_W / 2.0
        hl = BAR_LEN / 2.0
        a = np.maximum(self.blur0, fz)
        c = np.maximum(np.minimum(self.blur0, fz), 1e-4)
        zl = np.mod(Zw, PERIOD) - PERIOD / 2.0

        def Hf(u):
            return np.where(u <= -a / 2, 0.0, np.where(u >= a / 2, u, (u + a / 2) ** 2 / (2 * a)))

        def F(u):
            return (Hf(u + c / 2) - Hf(u - c / 2)) / c

        cov = np.zeros_like(X)
        taps = 5
        rx = BAR_RX * hw
        for i in range(taps):
            xi = np.abs(X + ((i + 0.5) / taps - 0.5) * fx)
            inside = xi < hw
            q = np.clip((xi - (hw - rx)) / rx, 0.0, 1.0)
            leff = (hl - BAR_CAP) + BAR_CAP * np.sqrt(np.maximum(0.0, 1.0 - q * q))
            ci = np.zeros_like(X)
            for m in (-1.0, 0.0, 1.0):
                zz = zl + m * PERIOD
                ci += F(zz + leff) - F(zz - leff)
            cov += np.where(inside, ci, 0.0)
        cov /= taps
        # far away the footprint spans several bars: settle to the duty cycle
        duty = (BAR_LEN - BAR_CAP * (2 - math.pi / 2)) / PERIOD
        far = smooth(PERIOD, 2.0 * PERIOD, a + c)
        inx = np.clip((hw - np.abs(X)) / np.maximum(fx, 1e-6) + 0.5, 0.0, 1.0)
        return np.clip(cov * (1 - far) + duty * inx * far, 0.0, 1.0)

    # ------------------------------------------------------------------
    def render_linear(self, n):
        cam_z, cam_x, yaw, pitch, roll = self.camera(n)
        f, w, h = self.f, self.w, self.h
        cr, sr = math.cos(roll), math.sin(roll)
        cp, sp = math.cos(pitch), math.sin(pitch)
        cyw, syw = math.cos(yaw), math.sin(yaw)

        r0, r1 = self.row0, self.row1
        U = self.U
        V = self.V[r0:r1]
        u = U * cr - V * sr
        v = U * sr + V * cr
        dy = v * cp + sp
        dz1 = -v * sp + cp
        dx = u * cyw + dz1 * syw
        dz = -u * syw + dz1 * cyw
        az = dx / dz
        el = dy / dz

        light = np.zeros((h, w, 3), np.float32)

        # ---- horizon glow (world-anchored, straddles the horizon)
        ga = np.exp(-0.5 * (az / 0.088) ** 2)
        gv = np.where(el >= 0, np.exp(-np.power(np.maximum(el, 0) / 0.024, 1.25)), np.exp(el / 0.011))
        glow = 0.145 * ga * gv
        wide = 0.014 * np.exp(-0.5 * (az / 0.24) ** 2) * np.where(el >= 0, np.exp(-el / 0.05), np.exp(el / 0.02))
        band = light[r0:r1]
        band += (glow + wide)[..., None] * self.c_signal[None, None, :]

        # ---- ground plane
        ground = dy < -1e-5
        tt = CAM_H / np.maximum(-dy, 1e-5)
        Zr = np.minimum(tt * dz, 6000.0)
        Xg = cam_x + Zr * az
        Zw = Zr + cam_z
        # footprint of one pixel on the road, widened by a mild depth-of-field
        # blur for the far road (focus sits on the near bars)
        coc = DOF_PX * self.scale * np.clip(1.0 - FOCUS_M / Zr, 0.0, 1.0)
        spread = np.sqrt(1.0 + coc * coc)
        fx = Zr / f * spread
        fz = Zr * Zr / (f * CAM_H) * spread
        blur = np.sqrt(self.blur0 ** 2 + fz ** 2)
        haze = np.exp(-Zr / 190.0)

        # illumination: own headlights + streetlight pools + a little ambient
        lat = 0.25 + 0.75 * np.exp(-0.5 * (az / 0.15) ** 2)
        e_head = lat * smooth(4.0, 10.0, Zr) / (1.0 + (Zr / 30.0) ** 2)
        e_pool = np.zeros_like(Zr)
        for (px, pz, ps) in POOLS:
            dzp = np.mod(Zw - pz + LOOP_M / 2, LOOP_M) - LOOP_M / 2
            e_pool += ps * np.exp(-0.5 * (((Xg - px) / 2.5) ** 2 + (dzp / 5.0) ** 2))

        e_pool *= smooth(4.5, 12.0, Zr)
        tex_f = self.fine.sample(Xg, Zw, blur)
        tex_c = self.coarse.sample(Xg, Zw, blur)
        edge = smooth(ROAD_HALF + 0.45 + fx, ROAD_HALF + 0.05 - fx, np.abs(Xg))
        albedo = (0.50 + 0.50 * edge) * np.clip(1.0 + 0.15 * tex_f + 0.10 * tex_c, 0.0, 3.0)
        road = (albedo * (0.036 * e_head + 0.003))[..., None] * self.c_road[None, None, :] \
            + (albedo * 0.036 * e_pool)[..., None] * self.c_pool[None, None, :]

        # lane bars (only where they can be)
        hw = BAR_W / 2.0
        near = ground & (np.abs(Xg) < hw + fx)
        cov = np.zeros_like(Zr)
        if near.any():
            cov[near] = self.bars(Xg[near], Zw[near], fx[near], fz[near])
        b_lat = 0.30 + 0.70 * np.exp(-0.5 * (az / 0.11) ** 2)
        b_head = b_lat * smooth(4.0, 9.0, Zr) / (1.0 + (Zr / 60.0) ** 1.6)
        paint = (0.80 * b_head + 0.50 * e_pool + 0.02) * (1.0 + 0.045 * tex_f + 0.03 * tex_c)
        bar = paint[..., None] * self.c_paint[None, None, :]

        # thin solid edge lines, worn and much dimmer than the centre bars
        ecov = np.clip((0.065 - np.abs(np.abs(Xg) - ROAD_HALF)) / np.maximum(fx, 1e-6) + 0.5, 0.0, 1.0) \
            * np.minimum(1.0, 0.13 / np.maximum(fx, 1e-6))
        cov = np.maximum(cov, 0.0)
        surf = road + cov[..., None] * (bar - road)
        surf = surf + (ecov * 0.20 / (1.0 + (Zr / 55.0) ** 2) * (1.0 + 0.25 * tex_c))[..., None] * (bar - surf)
        band += np.where(ground[..., None], surf * haze[..., None], 0.0)

        # ---- out-of-focus city lights
        quiet = self.quiet
        for (lx, ly, lz, col, strength, size) in self.lights:
            k0 = math.floor((cam_z - lz) / LOOP_M) + 1
            for k in range(k0, k0 + 5):
                zr = lz + k * LOOP_M - cam_z
                if zr < 20.0 or zr > 300.0:
                    continue
                ddx = lx - cam_x
                x1 = ddx * cyw - zr * syw
                z1 = ddx * syw + zr * cyw
                y2 = ly * cp - z1 * sp
                z2 = ly * sp + z1 * cp
                uu, vv = x1 / z2, y2 / z2
                pu = uu * cr + vv * sr
                pv = -uu * sr + vv * cr
                px = self.cx + f * pu
                py = self.cy - f * pv
                rad = 23.0 * self.scale * size * (1.0 - 14.0 / zr)
                if px < -rad - 2 or px > w + rad + 2:
                    continue
                inten = 0.19 * strength * min(1.0, (100.0 / zr) ** 1.4) * float(smooth(300.0, 170.0, zr))
                x0 = max(0, int(px - rad - 2)); x1i = min(w, int(px + rad + 3))
                y0 = max(0, int(py - rad - 2)); y1i = min(h, int(py + rad + 3))
                if x0 >= x1i or y0 >= y1i:
                    continue
                xx = np.arange(x0, x1i, dtype=np.float32)[None, :] + 0.5 - px
                yy = np.arange(y0, y1i, dtype=np.float32)[:, None] + 0.5 - py
                d = np.sqrt(xx * xx + yy * yy)
                soft = max(1.5 * self.scale, 0.22 * rad)
                a = smooth(rad, rad - soft, d) * (0.82 + 0.18 * (d / rad) ** 2)
                light[y0:y1i, x0:x1i] += (inten * a * quiet[y0:y1i, x0:x1i])[..., None] * col[None, None, :]

        return self.backdrop + light * self.lightmask[..., None]

    # ------------------------------------------------------------------
    def render(self, n):
        img = to_srgb(self.render_linear(n))
        rs = np.random.RandomState((SEED + 1000 + (n % NFRAMES)) % (2 ** 31))
        m = GRAIN_SOFT
        g = rs.standard_normal((self.h + 2 * m, self.w + 2 * m)).astype(np.float32)
        # very slightly soft grain survives 4:2:0 and the encoder better than white noise
        for _ in range(m):
            g = (g[:-2] + 2 * g[1:-1] + g[2:]) * 0.25
            g = (g[:, :-2] + 2 * g[:, 1:-1] + g[:, 2:]) * 0.25
        g *= GRAIN / max(float(g.std()), 1e-9)
        img = img + g[..., None]
        return (np.clip(img, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)


_film = None


def _init(scale):
    global _film
    _film = Film(scale)


def _work(n):
    return _film.render(n).tobytes()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", action="store_true", help="write rgb24 frames to stdout")
    ap.add_argument("--still", nargs=2, metavar=("FRAME", "PATH"))
    ap.add_argument("--quality", type=int, default=85)
    ap.add_argument("--scale", type=float, default=1.0)
    ap.add_argument("--frames", type=int, default=NFRAMES, help="number of frames to write (may exceed one loop)")
    ap.add_argument("--start", type=int, default=0)
    ap.add_argument("--workers", type=int, default=0)
    ap.add_argument("--info", action="store_true")
    a = ap.parse_args()

    if a.info:
        print(f"size={int(round(W * a.scale))}x{int(round(H * a.scale))} fps={FPS} frames={NFRAMES} "
              f"duration={NFRAMES / FPS:.3f}s loop={LOOP_M:.1f}m bars={N_BARS}")
        return
    if a.still:
        from PIL import Image
        film = Film(a.scale)
        im = Image.fromarray(film.render(int(a.still[0])), "RGB")
        if a.still[1].lower().endswith((".jpg", ".jpeg")):
            im.save(a.still[1], quality=a.quality, subsampling=0, optimize=True)
        else:
            im.save(a.still[1])
        return
    if a.raw:
        import os
        workers = a.workers or max(1, (os.cpu_count() or 2) - 1)
        out = sys.stdout.buffer
        with Pool(workers, initializer=_init, initargs=(a.scale,)) as pool:
            for i, buf in enumerate(pool.imap(_work, range(a.start, a.start + a.frames), chunksize=2)):
                out.write(buf)
                if i % 30 == 0:
                    print(f"frame {i}/{a.frames}", file=sys.stderr, flush=True)
        out.flush()
        return
    ap.print_help()


if __name__ == "__main__":
    main()
