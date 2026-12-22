"""Cut the art of prompts 304-308 off its magenta background.
Usage: python3 tools/cut_ui307.py RAW_DIR OUT_DIR [name ...]
RAW_DIR holds pot_empty.png, win_wreath_gold.png, offer_plank.png, shop_bundle_v2.png, label_timer_v2.png."""
import sys, os
from PIL import Image
sys.argv, args = sys.argv[:1], sys.argv[1:]
from cut_ui277 import cut
RAW, OUT, only = args[0], args[1], args[2:]
# file -> sprite name, height of the drawing in px (the size of the sprite it stands beside or replaces)
MAP = {"pot_empty": ("pot_empty", 150), "win_wreath_gold": ("win_wreath_gold", 497), "offer_plank": ("offer_plank", 200),
       "shop_bundle_v2": ("shop_bundle_v2", 299), "label_timer_v2": ("ic_watch", 160)}
for src, (name, h) in MAP.items():
    if only and name not in only: continue
    im = cut(os.path.join(RAW, src + ".png"))
    r = h / im.height
    im.resize((round(im.width * r), h), Image.LANCZOS).save(os.path.join(OUT, name + ".png"))
    print(name, (round(im.width * r), h))
