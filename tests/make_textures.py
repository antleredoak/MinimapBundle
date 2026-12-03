# SPDX-License-Identifier: MIT
"""Draws MinimapBundle's images from scratch (no game art, no other work).

  Media/MinimapBundle.tga   the icon: addon list, bundle button, settings window
                            (64 x 64, uncompressed 32-bit TGA, bottom-left origin, BGRA)

The icon, "Gathered Buttons", is painted in the style of the game's own icons, a sibling of ClearView's: a brass
ring (the minimap's frame) in swirling green mist, and inside it the land seen from above (grass, earth, a lake, a
river and a road), with three round buttons gathered in a bunch on it, each a gem in a gold rim like a minimap
button's. Dark at the edges, with the bevelled edge the game's icons have. It is drawn at 1024 px and scaled down.

Everything random comes from fixed seeds, so the file is reproduced byte for byte with the versions pinned in
tests/requirements.txt.

Usage:  python3 make_textures.py [--check] [--png <file>]
          writes Media/MinimapBundle.tga next to this tests folder;
          --check compares instead of writing (exit 1 if the shipped file differs);
          --png also writes the 512 px logo (docs/logo.png: README, GitHub, CurseForge)
"""
import argparse, sys, pathlib
import numpy as np
from PIL import Image, ImageFilter

S = 1024  # drawing size
HERE = pathlib.Path(__file__).resolve().parent
MEDIA = HERE.parent / "Media"

Y, X = np.mgrid[0:S, 0:S].astype(np.float32)
X = (X + 0.5) / S
Y = (Y + 0.5) / S

# ---------------------------------------------------------------- painting helpers


def rgb(c):
    return np.array(c[:3], dtype=np.float32) / 255.0


def aa(d):
    return np.clip(d * S + 0.5, 0, 1)


def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def noise(scale, seed):
    """Value noise: a random grid scale x scale, smoothly enlarged."""
    rng = np.random.default_rng(seed)
    small = (rng.random((scale, scale)) * 255).astype(np.uint8)
    return np.asarray(Image.fromarray(small, "L").resize((S, S), Image.BICUBIC), dtype=np.float32) / 255.0


def fbm(seed, base=4, octaves=5, persistence=0.55):
    total, amp, norm = np.zeros((S, S), np.float32), 1.0, 0.0
    for i in range(octaves):
        total += amp * noise(base * (2 ** i), seed + i)
        norm += amp
        amp *= persistence
    return total / norm


def sample(img, x, y):
    """Bilinear sample of a 2D array at normalized coordinates."""
    h, w = img.shape
    fx = np.clip(x * w - 0.5, 0, w - 1.001)
    fy = np.clip(y * h - 0.5, 0, h - 1.001)
    x0, y0 = fx.astype(int), fy.astype(int)
    tx, ty = fx - x0, fy - y0
    a = img[y0, x0] * (1 - tx) + img[y0, x0 + 1] * tx
    b = img[y0 + 1, x0] * (1 - tx) + img[y0 + 1, x0 + 1] * tx
    return a * (1 - ty) + b * ty


def warped(seed, strength=0.12, base=3):
    """Swirling smoke: noise looked up through noise."""
    n1, n2 = fbm(seed, base), fbm(seed + 50, base)
    f = fbm(seed + 100, base + 1)
    return sample(f, X + (n1 - 0.5) * strength * 2, Y + (n2 - 0.5) * strength * 2)


def lerp_color(stops, t):
    out = np.zeros(t.shape + (3,), np.float32)
    ts = [s[0] for s in stops]
    for ch in range(3):
        out[..., ch] = np.interp(t, ts, [s[1][ch] / 255 for s in stops])
    return out


def over(base, color, m, alpha=1.0):
    a = np.clip(m * alpha, 0, 1)[..., None]
    col = color if isinstance(color, np.ndarray) else rgb(color)
    base[:] = base * (1 - a) + col * a
    return base


def add(base, color, m, alpha=1.0):
    col = color if isinstance(color, np.ndarray) else rgb(color)
    base[:] = np.clip(base + col * np.clip(m * alpha, 0, 1)[..., None], 0, 1)
    return base


def circle(cx, cy, r):
    return aa(r - np.sqrt((X - cx) ** 2 + (Y - cy) ** 2))


def dist(cx, cy):
    return np.sqrt((X - cx) ** 2 + (Y - cy) ** 2)


def glow(cx, cy, r, power=2.0):
    return np.clip(1 - dist(cx, cy) / r, 0, 1) ** power


def blur(m, r):
    img = Image.fromarray((np.clip(m, 0, 1) * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(r * S))
    return np.asarray(img, dtype=np.float32) / 255


def vignette(img, strength=0.75, inner=0.42):
    d = np.maximum(np.abs(X - 0.5), np.abs(Y - 0.5)) * 0.55 + dist(0.5, 0.5) * 0.45
    v = smooth(inner, 0.72, d)
    img[:] = img * (1 - strength * v[..., None])


def frame_edge(img):
    """The dark bevelled edge many of the game's icons have painted in."""
    e = np.minimum(np.minimum(X, 1 - X), np.minimum(Y, 1 - Y))
    img[:] = img * (1 - 0.55 * smooth(0.035, 0.0, e)[..., None])
    hi = smooth(0.03, 0.012, e) * smooth(0.0, 0.012, e) * np.clip((1.2 - X - Y), 0, 1)
    add(img, (255, 240, 210), hi, 0.10)


def finish(img, seed=1):
    # a painted look: soft brush-like streaks of light and shade, and contrast
    streaks = sample(fbm(seed + 500, 6, 4), X * 0.6 + Y * 0.25, Y * 1.8)
    img[:] = np.clip(img * (0.92 + 0.16 * streaks[..., None]), 0, 1)
    img[:] = np.clip((img - 0.5) * 1.08 + 0.5, 0, 1)
    return Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8), "RGB")


# ---------------------------------------------------------------- the icon


def button(img, cx, cy, r, face):
    """A round button seen from the front: a gem, lit from the top left, in a gold rim."""
    d = dist(cx, cy)
    over(img, (4, 6, 8), blur(circle(cx + 0.008, cy + 0.016, r * 1.02), 0.012), 0.65)
    t = np.clip(d / (r * 0.78), 0, 1)
    lit = np.clip(0.5 - ((X - cx) + (Y - cy)) / (2 * r) * 0.9, 0, 1)
    gem = lerp_color([(0, face[2]), (0.5, face[1]), (1, face[0])], np.clip(lit * 0.9 + (1 - t) * 0.25, 0, 1))
    over(img, gem, circle(cx, cy, r * 0.80))
    add(img, (255, 255, 255), glow(cx - r * 0.28, cy - r * 0.32, r * 0.30, 1.6), 0.55)
    add(img, (255, 255, 255), circle(cx - r * 0.30, cy - r * 0.34, r * 0.09), 0.8)
    rim = aa(r * 0.20 - np.abs(d - r * 0.88))
    light = np.clip(0.5 - ((X - cx) + (Y - cy)) / (2 * r) * 0.95, 0, 1)
    groove = smooth(r * 0.05, 0.0, np.abs(d - r * 0.88))
    metal = lerp_color([(0, (60, 34, 10)), (0.45, (170, 110, 40)), (0.75, (240, 196, 105)), (1, (255, 248, 210))],
                       np.clip(light - groove * 0.25, 0, 1))
    over(img, metal, rim)


def gathered_buttons():
    img = np.zeros((S, S, 3), np.float32)
    mist = warped(31, 0.18, 3)
    img[:] = lerp_color([(0, (12, 26, 26)), (0.45, (44, 80, 76)), (0.75, (110, 150, 138)), (1, (196, 220, 206))], mist)
    cx, cy, R = 0.5, 0.5, 0.345
    # the view: the land seen from above, as on the minimap: grass, earth, a lake, a river, a road
    land = fbm(41, 5, 5)
    view = lerp_color([(0, (40, 70, 100)), (0.30, (60, 96, 120)), (0.34, (150, 140, 96)), (0.42, (96, 120, 56)),
                       (0.65, (70, 96, 44)), (0.82, (120, 104, 64)), (1, (150, 136, 100))], land)
    river = np.abs(Y - 0.62 - 0.08 * np.sin(X * 9.0) - 0.05 * (fbm(43, 3, 3) - 0.5)) < 0.016
    over(view, (70, 110, 150), blur(river.astype(np.float32), 0.003))
    road = np.abs(X - 0.30 - 0.12 * np.sin(Y * 7.0 + 1.0)) < 0.008
    over(view, (190, 168, 120), blur(road.astype(np.float32), 0.003), 0.75)
    view[:] = view * (0.55 + 0.45 * fbm(47, 12, 3))[..., None]
    view[:] = view * (1 - 0.55 * smooth(0.12, R, dist(cx, cy)))[..., None]
    over(img, view, circle(cx, cy, R))
    # the gathered buttons: three, in a bunch
    button(img, 0.5, 0.385, 0.105, ((150, 230, 255), (40, 120, 220), (10, 30, 90)))
    button(img, 0.385, 0.575, 0.105, ((170, 255, 160), (40, 170, 70), (10, 60, 20)))
    button(img, 0.615, 0.575, 0.105, ((255, 190, 140), (220, 70, 40), (90, 15, 10)))
    # the ring: bronze and gold, lit from the top left, with notches (as ClearView's window)
    d = dist(cx, cy)
    ring = aa(0.036 - np.abs(d - (R + 0.022)))
    light = np.clip(0.5 - ((X - cx) + (Y - cy)) / (2 * (R + 0.02)) * 0.9, 0, 1)
    groove = smooth(0.006, 0.0, np.abs(np.abs(d - (R + 0.022)) - 0.018))
    metal = lerp_color([(0, (50, 28, 10)), (0.45, (160, 100, 36)), (0.75, (235, 190, 100)), (1, (255, 245, 200))],
                       np.clip(light * 0.95 - groove * 0.35, 0, 1))
    over(img, (5, 5, 10), blur(aa(0.045 - np.abs(d - (R + 0.025))), 0.02), 0.6)
    over(img, metal, ring)
    ang = np.arctan2(Y - cy, X - cx)
    notch = (np.abs(((ang / (2 * np.pi)) * 12) % 1 - 0.5) < 0.06) * aa(0.012 - np.abs(d - (R + 0.02)))
    over(img, (50, 28, 8), notch, 0.85)
    vignette(img, 0.8)
    frame_edge(img)
    return finish(img, 31)


def tga(img):
    """Uncompressed 32-bit TGA, bottom-left origin, BGRA."""
    w, h = img.size
    header = bytes([0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, w & 255, w >> 8, h & 255, h >> 8, 32, 8])
    px_ = np.asarray(img.convert("RGBA"), dtype=np.uint8)[::-1]  # bottom row first
    bgra = px_[..., [2, 1, 0, 3]]
    return header + bgra.tobytes()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--check", action="store_true")
    p.add_argument("--png")
    a = p.parse_args()
    logo = gathered_buttons().resize((512, 512), Image.LANCZOS)
    data = tga(logo.resize((64, 64), Image.LANCZOS))
    target = MEDIA / "MinimapBundle.tga"
    if a.check:
        same = target.exists() and target.read_bytes() == data
        print(("same: " if same else "DIFFERENT: ") + str(target))
        sys.exit(0 if same else 1)
    MEDIA.mkdir(exist_ok=True)
    target.write_bytes(data)
    print("wrote", target, len(data), "bytes")
    if a.png:
        logo.save(a.png)
        print("wrote", a.png)


if __name__ == "__main__":
    main()
