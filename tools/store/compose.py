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
BG = {"1_game": "japan_puzzle", "2_japan": "japan_garden", "3_hint": "cottage_puzzle", "3_win": "cottage_garden", "4_tropic": "tropic_garden",
      "5_album": "desert_garden", "6_moon": "moon_garden", "7_daily": "cottage_puzzle"}
LOCS = {"en": ["en-US", "en-GB"], "es": ["es-ES", "es-MX"], "de": ["de-DE"], "fr": ["fr-FR"], "pt": ["pt-BR"], "nl": ["nl-NL"], "ar": ["ar-SA"]}

NOTO = {"ja": "NotoSansCJKjp-Black.otf", "ko": "NotoSansCJKkr-Black.otf", "zh-Hans": "NotoSansCJKsc-Black.otf",
        "zh-Hant": "NotoSansCJKtc-Black.otf", "th": "NotoSansThai-Black.ttf", "hi": "NotoSansDevanagari-Black.ttf",
        "ar": "NotoSansArabic-Black.ttf"}

def font_for(lang, size):
    """Nunito Black for Latin/Cyrillic; Noto Black for scripts it lacks (FONTS_DIR, downloaded in CI).
    Needs Pillow with raqm (brew fribidi) so Thai marks and Arabic joining shape correctly."""
    path = os.path.join(ROOT, "App", "Resources", "Fonts", "Nunito-Black.ttf")
    if lang in NOTO:
        path = os.path.join(os.environ.get("FONTS_DIR", "/tmp/fonts"), NOTO[lang])
        if not os.path.exists(path): sys.exit(f"missing font {path}")
    kw = {"layout_engine": ImageFont.Layout.RAQM} if features.check("raqm") else {}
    return ImageFont.truetype(path, size, **kw)

def wrap(draw, text, f, maxw):
    if "\n" in text: return text.split("\n")     # hand-made breaks (CJK)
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

def before_after(a, b):
    """One frame from two shots of the same screen: `a` (before) on the upper left, `b` (after) on the
    lower right, cut along a slanted cream line. Only the garden itself is split: the bars above it and the
    task plank below it come whole from `b` (a cut through the plank glued two object names into one word)."""
    w, h = b.size
    a = a.resize((w, h))
    y1, y2 = int(h * 0.335), int(h * 0.79)          # the band of the garden between the HUD and the task plank
    x1, x2 = int(w * 0.80), int(w * 0.20)          # the cut runs from (x1, y1) down to (x2, y2)
    S = 2                                            # mask drawn at double size for a smooth edge
    m = Image.new("L", (w * S, h * S), 255)
    ImageDraw.Draw(m).polygon([(0, y1 * S), (x1 * S, y1 * S), (x2 * S, y2 * S), (0, y2 * S)], fill=0)
    out = Image.composite(b, a, m.resize((w, h), Image.LANCZOS))
    line = Image.new("L", (w * S, h * S), 0)
    ImageDraw.Draw(line).line([(x1 * S, y1 * S), (x2 * S, y2 * S)], fill=255, width=14 * S)
    line = line.resize((w, h), Image.LANCZOS)
    out.paste((60, 40, 20), (0, 6), line.filter(ImageFilter.GaussianBlur(8)).point(lambda v: v // 2))
    out.paste((255, 247, 228), (0, 0), line)
    return out

def compose(raw, lang, name):
    bg = Image.open(os.path.join(SPR, f"bg_{BG[name]}.jpg")).convert("RGB").resize((W, H))
    bg = bg.filter(ImageFilter.GaussianBlur(28))
    bg = Image.blend(bg, Image.new("RGB", (W, H), (40, 60, 30)), 0.25)
    shot = Image.open(raw).convert("RGB")
    before = raw[:-4] + "_before.png"
    if os.path.exists(before): shot = before_after(Image.open(before).convert("RGB"), shot)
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
    if not features.check("raqm"): sys.exit("Pillow without raqm: Thai/Arabic/Hindi would render wrong")
    for lang in sorted(os.listdir(raw_dir)):
        for p in sorted(glob.glob(os.path.join(raw_dir, lang, "*.png"))):
            name = os.path.basename(p)[:-4]
            if name.endswith("_before"): continue      # the other half of a before/after frame
            img = compose(p, lang, name)
            for loc in LOCS.get(lang, [lang]):
                o = os.path.join(out, loc, "APP_IPHONE_67"); os.makedirs(o, exist_ok=True)
                img.save(os.path.join(o, name + ".png"))
        print(lang, "ok")
