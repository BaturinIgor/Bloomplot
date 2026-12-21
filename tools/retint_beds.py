"""Move a bed tile's hue (and brightness) so two beds never read as the same colour.
Round 6: bed_blue (hue 198) and bed_teal (192) looked alike on levels 120 and 200.
Usage: python3 tools/retint_beds.py name hue_deg value_scale [name hue_deg value_scale …]"""
import sys, os
import numpy as np
from PIL import Image
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "App", "Resources", "Sprites")
a = sys.argv[1:]
for name, hue, vs in zip(a[0::3], a[1::3], a[2::3]):
    p = os.path.join(root, name + ".png")
    im = Image.open(p).convert("RGBA")
    alpha = im.getchannel("A")
    hsv = np.asarray(im.convert("RGB").convert("HSV")).astype(np.float32)
    w = hsv[..., 1] * np.asarray(alpha)
    ang = hsv[..., 0] / 255 * 2 * np.pi
    mh = (np.arctan2((np.sin(ang) * w).sum(), (np.cos(ang) * w).sum()) / (2 * np.pi)) % 1
    hsv[..., 0] = (hsv[..., 0] + (float(hue) / 360 - mh) * 255) % 255
    hsv[..., 2] = np.clip(hsv[..., 2] * float(vs), 0, 255)
    out = Image.fromarray(hsv.astype(np.uint8), "HSV").convert("RGB")
    out.putalpha(alpha)
    out.save(p)
    print(name, "hue %.0f -> %s" % (mh * 360, hue))
