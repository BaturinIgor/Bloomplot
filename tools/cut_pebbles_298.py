"""Cut the 8 pebbles of prompt 298 (pebbles_set.png) into pebble_0..7.png.
Each pebble is what lies inside its dark outline; the painted soft shadow on white is dropped
(the game adds its own small shadow). Usage: python3 tools/cut_pebbles_298.py SET.png [OUT_DIR]"""
import sys, os
import numpy as np
from PIL import Image
from scipy import ndimage
src = sys.argv[1]
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(__file__), "..", "App", "Resources", "Sprites")
a = np.asarray(Image.open(src).convert("RGB")).astype(np.float32)
outline = a.max(-1) < 145
body = ndimage.binary_fill_holes(ndimage.binary_closing(outline, iterations=3))
lab, n = ndimage.label(body)
objs = [(sl, k + 1) for k, sl in enumerate(ndimage.find_objects(lab)) if (sl[0].stop - sl[0].start) > 60]
objs.sort(key=lambda o: (o[0][0].start // 200, o[0][1].start))
for i, (sl, k) in enumerate(objs):
    m = (lab[sl] == k).astype(np.float32)
    m = ndimage.gaussian_filter(m, 0.7)
    rgba = np.dstack([a[sl], np.clip(m, 0, 1) * 255]).astype(np.uint8)
    im = Image.fromarray(rgba, "RGBA")
    s = 160 / max(im.size)
    im.resize((round(im.width * s), round(im.height * s)), Image.LANCZOS).save(os.path.join(OUT, "pebble_%d.png" % i))
print(len(objs), "pebbles")
