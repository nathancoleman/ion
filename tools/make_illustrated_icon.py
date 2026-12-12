"""App icon for the Illustrated theme: Ion's four-pixel mark as inked tiles
over a flat landscape (sky, sun, snowy mountains, ground). --dark draws it at
night with a moon and stars. Renders at 4x and downsamples.

Usage: python make_illustrated_icon.py <out.png> [--dark]
"""
import random
import sys

import numpy as np
from PIL import Image, ImageDraw

out = sys.argv[1]
dark = "--dark" in sys.argv
S, K = 1024, 4
N = S * K
ink = (14, 18, 36) if dark else (28, 33, 48)
sky_top, sky_bottom = ((18, 30, 82), (41, 69, 140)) if dark else ((140, 189, 237), (214, 232, 247))
far, near = ((51, 64, 102), (69, 77, 97)) if dark else ((158, 176, 204), (120, 133, 153))
snow = (199, 209, 230) if dark else (255, 255, 255)
ground = (107, 117, 138) if dark else (219, 224, 219)
disc = (247, 247, 237) if dark else (255, 237, 158)
line = 10 * K

img = Image.new("RGB", (N, N))
d = ImageDraw.Draw(img)
horizon = int(N * 0.66)
for y in range(horizon):
    t = y / horizon
    d.line([(0, y), (N, y)], fill=tuple(int(a * (1 - t) + b * t) for a, b in zip(sky_top, sky_bottom)))
d.rectangle([0, horizon, N, N], fill=ground)

if dark:
    rng = random.Random(4)
    for _ in range(60):
        x, y, r = rng.random() * N, rng.random() * horizon * 0.75, (2 + rng.random() * 4) * K
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255))

# Sun or moon, partly behind the ridge.
cx, cy, r = N * 0.70, N * 0.30, N * 0.13
d.ellipse([cx - r * 1.25, cy - r * 1.25, cx + r * 1.25, cy + r * 1.25],
          fill=tuple(int(a * 0.7 + b * 0.3) for a, b in zip(sky_bottom, disc)))
d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=disc)


def ridge(peaks):
    return [(0, horizon)] + [(N * x, horizon - N * y) for x, y in peaks] + [(N, horizon)]


d.polygon(ridge([(0, 0.14), (0.20, 0.30), (0.40, 0.17), (0.62, 0.36), (0.82, 0.20), (1, 0.28)]), fill=far)
near_peaks = [(0, 0.08), (0.16, 0.22), (0.36, 0.07), (0.56, 0.24), (0.76, 0.09), (0.94, 0.20), (1, 0.16)]
near_poly = ridge(near_peaks)
d.polygon(near_poly, fill=near)
# Snow caps, clipped to the ridge with a mask.
caps = Image.new("L", (N, N), 0)
cd = ImageDraw.Draw(caps)
for x, y in near_peaks:
    if y > 0.15:
        tx, ty = N * x, horizon - N * y
        cd.polygon([(tx - N * 0.16, ty + N * 0.11), (tx, ty), (tx + N * 0.16, ty + N * 0.11),
                    (tx + N * 0.05, ty + N * 0.07), (tx - N * 0.03, ty + N * 0.09)], fill=255)
ridge_mask = Image.new("L", (N, N), 0)
ImageDraw.Draw(ridge_mask).polygon(near_poly, fill=255)
img.paste(Image.new("RGB", (N, N), snow), (0, 0),
          Image.fromarray(np.minimum(np.array(caps), np.array(ridge_mask))))
d = ImageDraw.Draw(img)
d.line(near_poly[1:-1], fill=ink, width=line // 2, joint="curve")
d.line([(0, horizon), (N, horizon)], fill=ink, width=line)

# Four square pixels in a row: flat white tiles with ink outlines and a hard
# comic-style offset shadow, standing on the ground.
r, gap = 62 * K, 168 * K
y0 = horizon + int(N * 0.12)
x0 = N / 2 - gap * 1.5
tile = (232, 238, 250) if dark else (255, 255, 255)
for i in range(4):
    cx = x0 + gap * i
    box = [cx - r, y0 - r, cx + r, y0 + r]
    d.rounded_rectangle([b + 14 * K for b in box], radius=14 * K, fill=ink)
    d.rounded_rectangle(box, radius=14 * K, fill=tile, outline=ink, width=line)

img.resize((S, S), Image.LANCZOS).save(out)
print("wrote", out)
