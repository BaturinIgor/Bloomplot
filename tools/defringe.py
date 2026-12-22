"""Remove the magenta key fringe left on older cut sprites.
Usage: python3 tools/defringe.py name [name…]   (names in App/Resources/Sprites, no .png)
Pink pixels within 4 px of transparency get the colour of the nearest clean opaque pixel;
pure fringe (mostly transparent and pink) is dropped. Never use on art that is pink by design."""
import sys, os
import numpy as np
from PIL import Image
from scipy import ndimage
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "App", "Resources", "Sprites")
for n in sys.argv[1:]:
    p = os.path.join(root, n + ".png")
    a = np.array(Image.open(p).convert("RGBA")).astype(np.int32)
    r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    near = ndimage.binary_dilation(al <= 20, iterations=4)
    pink = (r - g > 35) & (b - g > 35) & (al > 0)
    bad = pink & near
    good = (al > 200) & ~pink
    if bad.sum() == 0 or good.sum() == 0: print(n, "clean"); continue
    _, (iy, ix) = ndimage.distance_transform_edt(~good, return_indices=True)
    for c in range(3): a[..., c] = np.where(bad, a[..., c][iy, ix], a[..., c])
    a[..., 3] = np.where(bad & (al < 110), 0, al)          # thin pink haze: gone
    Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA").save(p, optimize=True)
    print(n, "fixed", int(bad.sum()), "px")
