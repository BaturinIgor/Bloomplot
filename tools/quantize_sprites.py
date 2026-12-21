"""Shrink sprite PNGs with libimagequant (pip install imagequant), keeping only files that still look
the same: premultiplied-colour PSNR >= 36 dB and mean alpha error < 1. Round 5: sprites were 52 MB.
Usage: python3 tools/quantize_sprites.py App/Resources/Sprites"""
import os, sys, io
import numpy as np, imagequant
from PIL import Image

def premul(a):
    return a[..., :3] * a[..., 3:] / 255.0

d = sys.argv[1]; before = after = kept = 0
for f in sorted(os.listdir(d)):
    if not f.endswith('.png'): continue
    p = os.path.join(d, f); size = os.path.getsize(p); before += size
    im = Image.open(p).convert('RGBA')
    q = imagequant.quantize_pil_image(im, dithering_level=1.0, max_colors=256, min_quality=0, max_quality=100)
    buf = io.BytesIO(); q.save(buf, format='PNG')
    a = np.asarray(im).astype(np.float32); b = np.asarray(Image.open(io.BytesIO(buf.getvalue())).convert('RGBA')).astype(np.float32)
    mse = ((premul(a) - premul(b)) ** 2).mean()
    psnr = 99 if mse == 0 else 10 * np.log10(255 ** 2 / mse)
    aerr = np.abs(a[..., 3] - b[..., 3]).mean()
    if psnr >= 36 and aerr < 1 and len(buf.getvalue()) < size * 0.9:
        open(p, 'wb').write(buf.getvalue()); after += len(buf.getvalue())
    else:
        after += size; kept += 1; print('kept', f, '%.1f dB' % psnr)
print('%.1f MB -> %.1f MB, %d kept as is' % (before / 1e6, after / 1e6, kept))
