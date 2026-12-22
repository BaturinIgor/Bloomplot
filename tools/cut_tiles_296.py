"""Soil tiles v3 (prompts 296-297, drawn after Igor's reference board).
Usage: python3 tools/cut_tiles_296.py RAW_DIR [OUT_DIR]
RAW_DIR: 01..10.png = pink, coral, peach, yellow, green, blue, purple, teal, orchid, cream.
The two painted pebbles are patched out with nearby soil (pebbles are a game mark here)."""
import sys, os
import numpy as np
from PIL import Image, ImageFilter
RAW = sys.argv[1]
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(__file__), "..", "App", "Resources", "Sprites")
NAMES = ["bed_pink", "bed_coral", "bed_peach", "bed_yellow", "bed_mint", "bed_blue", "bed_lilac", "bed_teal", "bed_lavender", "bed_cream"]
BOX = (153, 153, 871, 871)
# (y0, y1, x0, x1, dy) pebble box and where to copy soil from
PEBBLES = [(286, 362, 270, 370, 125), (668, 746, 640, 742, -125)]

def feather(h, w, r=10):
    m = np.zeros((h, w), np.float32); m[r:-r, r:-r] = 1
    return np.asarray(Image.fromarray((m * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r / 2))).astype(np.float32)[..., None] / 255

for i, nm in enumerate(NAMES, 1):
    a = np.asarray(Image.open(os.path.join(RAW, "%02d.png" % i)).convert("RGB")).astype(np.float32)
    for y0, y1, x0, x1, dy in PEBBLES:
        src = a[y0 + dy:y1 + dy, x0:x1]
        m = feather(y1 - y0, x1 - x0)
        a[y0:y1, x0:x1] = a[y0:y1, x0:x1] * (1 - m) + src * m
    im = Image.fromarray(a.astype(np.uint8)).crop(BOX)
    # white corners outside the rounded tile -> transparent
    arr = np.asarray(im).astype(np.float32)
    d = np.sqrt(((255 - arr) ** 2).sum(-1))
    alpha = np.clip((d - 14) / 40, 0, 1)
    from scipy import ndimage
    lab, _ = ndimage.label(alpha < 0.999)
    border = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))) - {0}
    alpha = np.where(np.isin(lab, list(border)), alpha, 1.0)
    al = np.maximum(alpha, 1e-3)[..., None]
    rgb = np.clip((arr - (1 - al) * 255) / al, 0, 255)
    # a little more colour, like the reference board (saturation x1.18 around each pixel's grey)
    grey = rgb.mean(-1, keepdims=True)
    rgb = np.clip(grey + (rgb - grey) * 1.18, 0, 255)
    out = Image.fromarray(np.dstack([rgb, alpha * 255]).astype(np.uint8), "RGBA").resize((256, 256), Image.LANCZOS)
    out.save(os.path.join(OUT, nm + ".png"))
