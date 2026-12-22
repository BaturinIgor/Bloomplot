"""Cut the icons of prompts 299-302 off their magenta background.
Usage: python3 tools/cut_ui299.py RAW_DIR OUT_DIR [name ...]
RAW_DIR holds 299_ic_bell.png, 300_ic_vibration.png, 301_ic_no_ads.png, 302_shop_garden_pack.png.
Icons get the same 8 px clear margin as ic_sound / ic_music."""
import sys, os
from PIL import Image
sys.argv, args = sys.argv[:1], sys.argv[1:]
from cut_ui277 import cut
RAW, OUT, only = args[0], args[1], args[2:]
# file -> sprite name, height of the drawing in px, clear margin
MAP = {"299_ic_bell": ("ic_bell", 160, 8), "300_ic_vibration": ("ic_vibration", 160, 8),
       "301_ic_no_ads": ("ic_no_ads", 160, 8), "302_shop_garden_pack": ("shop_garden_pack", 300, 0)}
for src, (name, h, pad) in MAP.items():
    if only and name not in only: continue
    im = cut(os.path.join(RAW, src + ".png"))
    r = h / im.height
    im = im.resize((round(im.width * r), h), Image.LANCZOS)
    out = Image.new("RGBA", (im.width + 2 * pad, im.height + 2 * pad), (0, 0, 0, 0))
    out.paste(im, (pad, pad))
    out.save(os.path.join(OUT, name + ".png"))
    print(name, out.size)
