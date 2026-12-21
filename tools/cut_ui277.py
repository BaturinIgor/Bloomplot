"""Cut the UI redraw art (prompts 277-285) off its magenta background.
Usage: python3 tools/cut_ui277.py RAW_DIR  (files 01.png..13.png in Igor's upload order)"""
import sys, os
import numpy as np
from PIL import Image
RAW = sys.argv[1] if len(sys.argv) > 1 else "."
OUT = os.path.join(os.path.dirname(__file__), "..", "App", "Resources", "Sprites")
# upload order -> sprite name, target height in px (None = keep, capped at 512)
MAP = {1: ("hud_plaque", 120), 2: ("hud_plus", 128), 3: ("booster_disc", 256), 5: ("reward_chip", 120),
       6: ("btn_wide_green", 180), 14: ("count_badge", 96), 15: ("star_chest", 320), 7: ("btn_wide_gold", 180), 8: ("btn_wide_blue", 180), 9: ("btn_wide_purple", 180)}

def cut(path):
    a = np.asarray(Image.open(path).convert("RGB")).astype(np.float32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    # how far from pure magenta (255,0,255)
    d = np.sqrt((255 - r) ** 2 + g ** 2 * 1.5 + (255 - b) ** 2)
    alpha = np.clip((d - 90) / 120, 0, 1)
    # only the background (and its soft rim) is keyed: semi-transparent pixels not reached from the border stay solid
    from scipy import ndimage
    soft = alpha < 0.999
    lab, _ = ndimage.label(soft)
    border = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))) - {0}
    # enclosed holes (lattice, broken planks) are keyed too when they hold pure magenta
    border |= set(np.unique(lab[d < 80])) - {0}
    outside = np.isin(lab, list(border))
    alpha = np.where(outside, alpha, 1.0)
    # un-blend the magenta from edge pixels
    m = np.array([255, 0, 255], np.float32)
    al = np.maximum(alpha, 1e-3)[..., None]
    rgb = np.clip((a - (1 - al) * m) / al, 0, 255)
    # kill leftover pink spill on soft edges: magenta-ness = min(r,b) - g
    spill = np.clip(np.minimum(rgb[..., 0], rgb[..., 2]) - rgb[..., 1] - 30, 0, 255)
    edge = outside & (alpha < 0.999)
    rgb[..., 0] -= spill * edge; rgb[..., 2] -= spill * edge
    out = np.dstack([np.clip(rgb, 0, 255), alpha * 255]).astype(np.uint8)
    im = Image.fromarray(out, "RGBA")
    return im.crop(im.getchannel("A").point(lambda v: 255 if v > 12 else 0).getbbox())

if __name__ == "__main__":
    for i, (name, h) in MAP.items():
        im = cut(os.path.join(RAW, "%02d.png" % i))
        r = h / im.height
        im = im.resize((round(im.width * r), h), Image.LANCZOS)
        im.save(os.path.join(OUT, name + ".png"), optimize=True)
        print(name, im.size)
