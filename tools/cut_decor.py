"""Cut zone-garden decor (prompts 205+) off magenta. Usage: python3 tools/cut_decor.py RAW.png decor_japan_lantern_1"""
import sys, os
from PIL import Image
sys.argv, args = [sys.argv[0], "."], sys.argv[1:]
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "cut_ui277.py")).read()
ns = {"__file__": os.path.join(os.path.dirname(os.path.abspath(__file__)), "cut_ui277.py")}
exec(src.split("for i, (name, h)")[0], ns)
OUT = ns["OUT"]
for i in range(0, len(args), 2):
    im = ns["cut"](args[i])
    if max(im.size) > 512:
        r = 512 / max(im.size); im = im.resize((round(im.width * r), round(im.height * r)), Image.LANCZOS)
    im.save(os.path.join(OUT, args[i + 1] + ".png"), optimize=True)
    print(args[i + 1], im.size)
