"""App Store screenshots: caption + game shot on a blurred garden backdrop, 1320×2868 (6.9").
Usage: python3 tools/store/compose.py RAW_DIR OUT_DIR
RAW_DIR/<lang>/<n>_<name>.png (from ios.yml mode=store) -> OUT_DIR/<asc-locale>/APP_IPHONE_67/<n>_<name>.png
Runs on the macOS CI runner (system CJK / Thai / Devanagari / Arabic fonts)."""
import os, sys, glob, json
from PIL import Image, ImageDraw, ImageFilter, ImageFont, features
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.join(HERE, "..", "..")
SPR = os.path.join(ROOT, "App", "Resources", "Sprites")
CAP = json.load(open(os.path.join(HERE, "captions.json"), encoding="utf-8"))
W, H = 1320, 2868
BG = {"1_game": "japan_puzzle", "2_japan": "japan_garden", "3_win": "cottage_garden", "4_tropic": "tropic_garden",
      "5_album": "desert_garden", "6_moon": "moon_garden", "7_daily": "cottage_puzzle"}
LOCS = {"en": ["en-US", "en-GB"], "es": ["es-ES", "es-MX"], "de": ["de-DE"], "fr": ["fr-FR"], "pt": ["pt-BR"], "nl": ["nl-NL"], "ar": ["ar-SA"]}

def font_for(lang, size):
    latin = os.path.join(ROOT, "App", "Resources", "Fonts", "Nunito-Black.ttf")
    cands = {"ja": ["/System/Library/Fonts/ヒラギノ角ゴシック W8.ttc", "/System/Library/Fonts/Hiragino Sans GB.ttc"],
             "zh-Hans": ["/System/Library/Fonts/Hiragino Sans GB.ttc", "/System/Library/Fonts/STHeiti Medium.ttc"],
             "zh-Hant": ["/System/Library/Fonts/Hiragino Sans GB.ttc", "/System/Library/Fonts/STHeiti Medium.ttc"],
             "ko": ["/System/Library/Fonts/AppleSDGothicNeo.ttc"],
             "th": ["/System/Library/Fonts/Thonburi.ttc", "/System/Library/Fonts/Supplemental/Thonburi.ttc"],
             "hi": ["/System/Library/Fonts/Kohinoor.ttc", "/System/Library/Fonts/Supplemental/DevanagariMT.ttc"],
             "ar": ["/System/Library/Fonts/GeezaPro.ttc", "/System/Library/Fonts/Supplemental/GeezaPro.ttc"]}.get(lang, [latin])
    for c in cands:
        if os.path.exists(c):
            idx = 2 if c.endswith("AppleSDGothicNeo.ttc") else (1 if c.endswith(("Thonburi.ttc", "GeezaPro.ttc")) else 0)
            try:
                kw = {"layout_engine": ImageFont.Layout.RAQM} if features.check("raqm") else {}
                return ImageFont.truetype(c, size, index=idx, **kw)
            except Exception:
                return ImageFont.truetype(c, size, index=0)
    print("no font for", lang); return ImageFont.truetype(latin, size)

def wrap(draw, text, f, maxw):
    words = text.split(" ") if " " in text else list(text)
    sep = " " if " " in text else ""
    full = sep.join(words)
    if draw.textlength(full, font=f) <= maxw: return [full]
    # Two balanced lines when they fit (no lonely last word).
    best = None
    for i in range(1, len(words)):
        a, b = sep.join(words[:i]), sep.join(words[i:])
        m = max(draw.textlength(a, font=f), draw.textlength(b, font=f))
        if m <= maxw and (best is None or m < best[0]): best = (m, [a, b])
    if best: return best[1]
    lines, cur = [], ""
    for w in words:
        t = (cur + sep + w) if cur else w
        if draw.textlength(t, font=f) <= maxw: cur = t
        else: lines.append(cur); cur = w
    if cur: lines.append(cur)
    return lines

def caption(img, lang, text):
    d = ImageDraw.Draw(img)
    size = 112
    while True:
        f = font_for(lang, size)
        lines = wrap(d, text, f, W - 160)
        if len(lines) <= 2 or size <= 70: break
        size -= 6
    lh = int(size * 1.2); y0 = 150 + (2 - len(lines)) * lh // 2
    for i, ln in enumerate(lines):
        tw = d.textlength(ln, font=f)
        d.text(((W - tw) / 2, y0 + i * lh), ln, font=f, fill=(255, 255, 255), stroke_width=10, stroke_fill=(92, 52, 24))

def compose(raw, lang, name):
    bg = Image.open(os.path.join(SPR, f"bg_{BG[name]}.jpg")).convert("RGB").resize((W, H))
    bg = bg.filter(ImageFilter.GaussianBlur(28))
    bg = Image.blend(bg, Image.new("RGB", (W, H), (40, 60, 30)), 0.25)
    shot = Image.open(raw).convert("RGB")
    sw = int(W * 0.80); sh = int(shot.height * sw / shot.width)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    mask = Image.new("L", (sw, sh), 0); ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw, sh), 70, fill=255)
    x = (W - sw) // 2; y = H - sh - 70
    shadow = Image.new("L", (W, H), 0); ImageDraw.Draw(shadow).rounded_rectangle((x, y + 18, x + sw, y + sh + 18), 70, fill=150)
    bg.paste((20, 30, 10), (0, 0), shadow.filter(ImageFilter.GaussianBlur(30)))
    frame = Image.new("L", (W, H), 0); ImageDraw.Draw(frame).rounded_rectangle((x - 14, y - 14, x + sw + 14, y + sh + 14), 84, fill=255)
    bg.paste((255, 247, 228), (0, 0), frame)
    bg.paste(shot, (x, y), mask)
    caption(bg, lang, CAP[lang][name])
    return bg

if __name__ == "__main__":
    raw_dir, out = sys.argv[1], sys.argv[2]
    print("raqm:", features.check("raqm"))
    for lang in sorted(os.listdir(raw_dir)):
        for p in sorted(glob.glob(os.path.join(raw_dir, lang, "*.png"))):
            name = os.path.basename(p)[:-4]
            img = compose(p, lang, name)
            for loc in LOCS.get(lang, [lang]):
                o = os.path.join(out, loc, "APP_IPHONE_67"); os.makedirs(o, exist_ok=True)
                img.save(os.path.join(o, name + ".png"))
        print(lang, "ok")
