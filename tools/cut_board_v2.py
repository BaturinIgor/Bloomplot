"""Cut the board v2 art (prompts 291-295) off its white background.
Usage: python3 tools/cut_board_v2.py RAW_DIR [OUT_DIR]
RAW_DIR has 01..13.png in Igor's upload order: 10 soil tiles, rim kit, pebble, tray frame.
Tiles get a hue/saturation nudge (colour tint only) so the 10 beds are easy to tell apart."""
import sys, os, colorsys
import numpy as np
from PIL import Image
from scipy import ndimage

RAW = sys.argv[1]
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(__file__), "..", "App", "Resources", "Sprites")
# upload index -> (sprite, target hue deg, target saturation, value scale)
TILES = {1: ("bed_pink", 345, 0.40, 1.0), 2: ("bed_blue", 208, 0.36, 1.02), 3: ("bed_peach", 24, 0.50, 1.0),
         4: ("bed_lilac", 272, 0.34, 1.0), 5: ("bed_mint", 98, 0.40, 1.08), 6: ("bed_yellow", 47, 0.56, 1.0),
         7: ("bed_coral", 4, 0.55, 0.96), 8: ("bed_teal", 174, 0.34, 0.98), 9: ("bed_lavender", 312, 0.30, 1.0),
         10: ("bed_cream", 38, 0.20, 1.04)}

def load(i):
    return np.asarray(Image.open(os.path.join(RAW, "%02d.png" % i)).convert("RGB")).astype(np.float32)

def key_white(a, seeds_extra=(), kill_shadow=False):
    """Alpha from distance to white, only for the white area reached from the border (and extra seeds)."""
    d = np.sqrt(((255 - a) ** 2).sum(-1))
    alpha = np.clip((d - 14) / 40, 0, 1)
    if kill_shadow:  # soft grey drop shadows: low saturation and light -> background
        mx, mn = a.max(-1), a.min(-1)
        sat = (mx - mn) / np.maximum(mx, 1)
        alpha = np.where((sat < 0.12) & (mx > 150), 0, alpha)
    soft = alpha < 0.999
    lab, _ = ndimage.label(soft)
    keep = set(np.unique(np.concatenate([lab[0], lab[-1], lab[:, 0], lab[:, -1]]))) - {0}
    for (y, x) in seeds_extra:
        if lab[y, x]: keep.add(lab[y, x])
    outside = np.isin(lab, list(keep))
    alpha = np.where(outside, alpha, 1.0)
    al = np.maximum(alpha, 1e-3)[..., None]
    rgb = np.clip((a - (1 - al) * 255) / al, 0, 255)
    return np.dstack([rgb, alpha * 255]).astype(np.uint8)

def crop(rgba, thr=12):
    im = Image.fromarray(rgba, "RGBA")
    return im.crop(im.getchannel("A").point(lambda v: 255 if v > thr else 0).getbbox())

def rgb2hsv(c):
    r, g, b = c[..., 0], c[..., 1], c[..., 2]
    mx, mn = c.max(-1), c.min(-1); d = mx - mn
    h = np.zeros_like(mx)
    m = d > 1e-6
    rr = m & (mx == r); gg = m & (mx == g) & ~rr; bb = m & ~rr & ~gg
    h[rr] = ((g - b)[rr] / d[rr]) % 6
    h[gg] = (b - r)[gg] / d[gg] + 2
    h[bb] = (r - g)[bb] / d[bb] + 4
    s = np.where(mx > 1e-6, d / np.maximum(mx, 1e-6), 0)
    return np.stack([h / 6, s, mx], -1)

def hsv2rgb(c):
    h, s, v = c[..., 0] * 6, c[..., 1], c[..., 2]
    i = np.floor(h).astype(int) % 6; f = h - np.floor(h)
    p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
    sel = [np.stack(x, -1) for x in [(v, t, p), (q, v, p), (p, v, t), (p, q, v), (t, p, v), (v, p, q)]]
    out = np.zeros(c.shape)
    for k in range(6): out[i == k] = sel[k][i == k]
    return out

def retint(im, hue, sat, vs):
    a = np.asarray(im).astype(np.float32) / 255
    rgb, al = a[..., :3], a[..., 3:]
    hsv = rgb2hsv(rgb)
    core = hsv[al[..., 0] > 0.9]
    # mean hue on the circle, weighted by saturation
    ang = core[:, 0] * 2 * np.pi; w = core[:, 1]
    mh = (np.arctan2((np.sin(ang) * w).sum(), (np.cos(ang) * w).sum()) / (2 * np.pi)) % 1
    ms = np.median(core[:, 1])
    hsv[..., 0] = (hsv[..., 0] + (hue / 360 - mh)) % 1
    hsv[..., 1] = np.clip(hsv[..., 1] * (sat / max(ms, 1e-3)), 0, 1)
    hsv[..., 2] = np.clip(hsv[..., 2] * vs, 0, 1)
    out = np.concatenate([hsv2rgb(hsv), al], -1)
    return Image.fromarray((out * 255).astype(np.uint8), "RGBA")

os.makedirs(OUT, exist_ok=True)
for i, (name, h, s, v) in TILES.items():
    im = crop(key_white(load(i)))
    im = retint(im, h, s, v).resize((256, 256), Image.LANCZOS)
    im.save(os.path.join(OUT, name + ".png"))

# Rim kit: 5 pieces; text labels are dropped (small components).
a = load(11)
rgba = key_white(a, kill_shadow=True)
mask = rgba[..., 3] > 128
lab, n = ndimage.label(mask)
objs = ndimage.find_objects(lab)
pieces = []
for k, sl in enumerate(objs, 1):
    hh, ww = sl[0].stop - sl[0].start, sl[1].stop - sl[1].start
    if max(hh, ww) < 150: continue
    pieces.append((sl[0].start, sl[1].start, k, sl))
pieces.sort(key=lambda p: (p[0] // 200, p[1]))
names = ["rim_straight", "rim_outer", "rim_inner", "rim_t", "rim_cross"]
for nm, (_, _, k, sl) in zip(names, pieces):
    part = rgba[sl].copy()
    part[..., 3] = np.where(lab[sl] == k, part[..., 3], 0)
    Image.fromarray(part, "RGBA").save(os.path.join(OUT, nm + "_raw.png"))
    print(nm, part.shape)

# pebble: keep only what is inside its dark outline (the painted cream shadow under it goes)
pb = load(12)
outline = pb.max(-1) < 120
body = ndimage.binary_fill_holes(ndimage.binary_closing(outline, iterations=2))
soft = ndimage.gaussian_filter(body.astype(np.float32), 0.8)
pr = np.dstack([pb, np.clip(soft, 0, 1) * 255]).astype(np.uint8)
crop(pr).save(os.path.join(OUT, "pebble_small.png"))
fr = load(13)
tray = key_white(fr, seeds_extra=[(fr.shape[0] // 2, fr.shape[1] // 2)])
# the painted inner bevel is a pale grey band: everything pale and grey inside the wood goes transparent
rgbf = tray[..., :3].astype(np.float32); mx, mn = rgbf.max(-1), rgbf.min(-1)
pale = (mx > 175) & ((mx - mn) / np.maximum(mx, 1) < 0.28)
yy, xx = np.mgrid[0:tray.shape[0], 0:tray.shape[1]]
h_, w_ = tray.shape[:2]
inner = (np.minimum.reduce([yy, xx, h_ - 1 - yy, w_ - 1 - xx]) > 40)
tray[..., 3] = np.where((pale | (tray[..., 3] < 230)) & inner, 0, tray[..., 3])
crop(tray).save(os.path.join(OUT, "board_tray.png"))

# Joint squares for the code: arms cut flat 0.85 x thickness from the joint centre.
def arm_center(al, axis):
    """Rows (axis=1 -> horizontal arm) or cols with the most opaque pixels: centre and thickness of that arm."""
    prof = (al > 128).sum(axis)
    full = prof > prof.max() * 0.5
    idx = np.where(full)[0]
    # the arm is the longest run of 'full' lines
    runs, start = [], idx[0]
    for a_, b_ in zip(idx, idx[1:]):
        if b_ != a_ + 1: runs.append((start, a_)); start = b_
    runs.append((start, idx[-1]))
    s, e = max(runs, key=lambda r: r[1] - r[0])
    return (s + e) / 2, e - s + 1

def joint(src, dst):
    im = Image.open(os.path.join(OUT, src))
    al = np.asarray(im)[..., 3].astype(np.float32)
    cy, th = arm_center(al, 1)   # horizontal arm rows
    cx, tv = arm_center(al, 0)   # vertical arm cols
    t = (th + tv) / 2
    half = 0.85 * t
    sq = im.crop((int(round(cx - half)), int(round(cy - half)), int(round(cx + half)), int(round(cy + half))))
    sq.resize((128, 128), Image.LANCZOS).save(os.path.join(OUT, dst))
    print(dst, "thickness", th, tv)

joint("rim_outer_raw.png", "rim_l.png")
joint("rim_t_raw.png", "rim_t.png")
joint("rim_cross_raw.png", "rim_x.png")
st = Image.open(os.path.join(OUT, "rim_straight_raw.png"))
st = st.resize((int(st.width * 64 / st.height), 64), Image.LANCZOS)
st.save(os.path.join(OUT, "rim_h.png")); st.rotate(90, expand=True).save(os.path.join(OUT, "rim_v.png"))
# groove wood = the same wood as the tray (its top band, mirrored so it tiles)
tr = np.asarray(Image.open(os.path.join(OUT, "board_tray.png")).convert("RGB"))
mid = tr[8:42, 300:676].astype(np.float32)
tile = np.concatenate([mid, mid[:, ::-1]], 1)
tile = np.concatenate([tile, tile[::-1]], 0)
Image.fromarray(tile.astype(np.uint8), "RGB").save(os.path.join(OUT, "wood_groove.png"))
for f in ([] if os.environ.get("KEEP") else os.listdir(OUT)):
    if f.endswith("_raw.png"): os.remove(os.path.join(OUT, f))


# Pass 2 (Dec 18 evening, Igor: "reference looks better"): calmer soil and the reference palette.
# Fine detail is blended toward a blurred copy (the painted waves were too busy) and each tile is
# scaled to the mean colour sampled from Igor's reference board.
from PIL import ImageFilter
REF = {'bed_pink': (238, 172, 184), 'bed_coral': (236, 138, 118), 'bed_peach': (244, 182, 140), 'bed_yellow': (246, 214, 120),
       'bed_mint': (160, 206, 112), 'bed_blue': (150, 192, 228), 'bed_lilac': (150, 112, 200), 'bed_teal': (130, 205, 200),
       'bed_lavender': (200, 150, 210), 'bed_cream': (238, 222, 190)}
for nm, tc in REF.items():
    im = Image.open(os.path.join(OUT, nm + ".png")).convert("RGBA")
    a = np.asarray(im).astype(np.float32); rgb, al = a[..., :3], a[..., 3:]
    blur = np.asarray(im.filter(ImageFilter.GaussianBlur(10))).astype(np.float32)[..., :3]
    soft = rgb * 0.22 + blur * 0.78
    core = soft[al[..., 0] > 250].mean(0); soft = soft * (np.array(tc) / core)
    Image.fromarray(np.concatenate([np.clip(soft, 0, 255), al], -1).astype(np.uint8), "RGBA").save(os.path.join(OUT, nm + ".png"))
