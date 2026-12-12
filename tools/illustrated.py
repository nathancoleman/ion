"""Draws a recolored car photo as a flat, inked illustration for the Illustrated theme.

Usage: python illustrated.py <car-<paint>.png> <car-illustrated-<paint>.png>
Run it once per paint and angle (car-, car-side-, car-rear-) so the art
follows whichever paint the car is set to.
Input is the per-paint photo from recolor.py (transparent background, with its
ground shadow). Output is cel-shaded: flat color bands, a few crisp highlights
and dark ink outlines, in the style of in-car "illustrated" vehicle art.
Transparency is kept so the app's scene shows through.
"""
import sys

import cv2
import numpy as np
from PIL import Image

INK = np.array([28, 33, 48], np.float32) / 255  # deep navy, not pure black
SCALE = 2  # work at 2x so outlines stay crisp after the app scales it down

src, out = sys.argv[1], sys.argv[2]
rgba = np.array(Image.open(src).convert("RGBA"))
h0, w0 = rgba.shape[:2]
rgba = cv2.resize(rgba, (w0 * SCALE, h0 * SCALE), interpolation=cv2.INTER_CUBIC)
rgb8, alpha = rgba[..., :3].copy(), rgba[..., 3].astype(np.float32) / 255
# The ground shadow is near-black and semi-transparent; keep it as a flat
# shape, not paint.
lum0 = rgb8.astype(np.float32).mean(axis=2) / 255
shadow = (alpha > 0.04) & (alpha < 0.97) & (lum0 < 0.1)
body = (alpha > 0.5) & ~shadow
# Keep only the car itself (drops stray cutout specks).
n, labels, stats, _ = cv2.connectedComponentsWithStats(body.astype(np.uint8), 8)
body = labels == 1 + stats[1:, cv2.CC_STAT_AREA].argmax()
body = cv2.morphologyEx(body.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((7, 7), np.uint8)).astype(bool)

# 1. Flatten: repeated edge-preserving smoothing wipes out reflections and
#    texture but keeps panel lines and the lamp/glass shapes.
flat = rgb8
for _ in range(4):
    flat = cv2.bilateralFilter(flat, 9, 40, 9)
flat = cv2.pyrMeanShiftFiltering(flat, 10 * SCALE, 28)

# 2. Cel shading: quantize lightness into bands, keep (and boost) the color.
lab = cv2.cvtColor(flat, cv2.COLOR_RGB2LAB).astype(np.float32)
L, a, b = lab[..., 0] / 255, lab[..., 1] - 128, lab[..., 2] - 128
# Lift the darks and compress the range: illustrations are lighter and cleaner
# than photos (tires and glass end up slate, not black).
L = 0.16 + 0.80 * np.clip(L, 0, 1) ** 0.8
# Smooth hard before banding so each band is one clean shape, not speckle.
L = cv2.bilateralFilter(L.astype(np.float32), 0, 0.08, 6 * SCALE)
L = cv2.GaussianBlur(L, (0, 0), 2 * SCALE)
bands = np.array([0.24, 0.45, 0.68, 0.88])
idx = np.abs(L[..., None] - bands).argmin(axis=2).astype(np.uint8)
# Mode-like cleanup: median on the band index, then fill tiny islands.
idx = cv2.medianBlur(idx, 11 if SCALE == 1 else 15)
idx = cv2.medianBlur(idx, 9)
L = bands[idx]
# Specular highlights: the brightest bits of the photo become pure white chips.
src_l = cv2.cvtColor(rgb8, cv2.COLOR_RGB2LAB)[..., 0].astype(np.float32) / 255
spec = cv2.GaussianBlur(src_l, (0, 0), 1.5) > 0.86
L = np.where(spec, 0.97, L)
# Flatten the chroma per region and push saturation so paint reads as a poster color.
a = cv2.medianBlur(a.astype(np.float32), 5) * 1.35
b = cv2.medianBlur(b.astype(np.float32), 5) * 1.35
# Greys (tires, trim, glass) go cool slate like the ink, never neutral grey.
neutral = np.clip(1 - np.hypot(a, b) / 12, 0, 1)
a, b = a + neutral * 1.5, b - neutral * 9
toon = cv2.cvtColor(np.dstack([L * 255, a + 128, b + 128]).clip(0, 255).astype(np.uint8),
                    cv2.COLOR_LAB2RGB).astype(np.float32) / 255

# 3. Ink: interior lines from the flattened image, plus a heavier silhouette.
gray = cv2.cvtColor(flat, cv2.COLOR_RGB2GRAY)
edges = cv2.Canny(cv2.GaussianBlur(gray, (0, 0), 2.0), 40, 110)
edges[~cv2.erode(body.astype(np.uint8), np.ones((5, 5), np.uint8)).astype(bool)] = 0
# Drop specks so only real panel lines, lamps and glass outlines survive.
n, labels, stats, _ = cv2.connectedComponentsWithStats(edges, 8)
keep = np.zeros(n, bool)
keep[1:] = stats[1:, cv2.CC_STAT_AREA] >= 60 * SCALE
edges = keep[labels].astype(np.uint8) * 255
lines = cv2.dilate(edges, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (SCALE + 2,) * 2))
# Smooth the silhouette so the outer line is one confident stroke.
mask8 = (cv2.GaussianBlur(body.astype(np.float32), (0, 0), 2 * SCALE) > 0.5).astype(np.uint8) * 255
outline = cv2.morphologyEx(mask8, cv2.MORPH_GRADIENT,
                           cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5 * SCALE,) * 2))
ink = np.clip(cv2.GaussianBlur(np.maximum(lines, outline).astype(np.float32) / 255, (0, 0), 0.7) * 1.4, 0, 1)

color = toon * (1 - ink[..., None]) + INK * ink[..., None]

# 4. Ground shadow: one flat, soft-edged navy shape.
shadow_a = np.where(shadow, np.clip(alpha * 1.2, 0, 0.32), 0)
shadow_a = cv2.GaussianBlur(shadow_a.astype(np.float32), (0, 0), 1.0)
grown = cv2.dilate(mask8, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5 * SCALE,) * 2)) > 0
out_a = np.where(grown, np.maximum(alpha, ink), shadow_a)
color = np.where(grown[..., None], color, INK)

result = np.dstack([color, out_a])
result = cv2.resize(result, (w0, h0), interpolation=cv2.INTER_AREA)
Image.fromarray((result.clip(0, 1) * 255).astype(np.uint8), "RGBA").save(out, optimize=True)
print("wrote", out)
