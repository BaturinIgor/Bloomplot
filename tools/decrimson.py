"""Take the crimson rim off older cut sprites: their brown outline kept some of the magenta key.
Usage: python3 tools/decrimson.py [--check] name [name…]   (names in App/Resources/Sprites, no .png)
Only pixels within 3 px of transparency that are crimson (red > blue > green by a clear margin) are touched;
their blue is pulled down to green, which turns the rim into the outline brown. Lilac and purple art
(blue >= red) and pink art (blue close to green) are left alone. --check prints the crimson share of the
edge and exits 1 when any file is above 2 %."""
import sys, os
import numpy as np
from PIL import Image
from scipy import ndimage
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "App", "Resources", "Sprites")
args = sys.argv[1:]; check = "--check" in args; names = [a for a in args if a != "--check"]
bad = 0
for n in names:
    p = os.path.join(root, n + ".png")
    a = np.array(Image.open(p).convert("RGBA")).astype(np.int32)
    r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    near = ndimage.binary_dilation(al <= 20, iterations=3) & (al > 20)
    crimson = (r - g > 35) & (b - g > 25) & (r > b + 15) & near
    share = 100 * crimson.sum() / max(1, near.sum())
    if check:
        print("%-22s %5.1f %%" % (n, share)); bad += share > 2; continue
    a[..., 2] = np.where(crimson, g + (b - g) * 15 // 100, b)
    a[..., 0] = np.where(crimson, r * 88 // 100, r)
    Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA").save(p)
    print("%-22s %5.1f %% of the edge fixed" % (n, share))
sys.exit(1 if check and bad else 0)
