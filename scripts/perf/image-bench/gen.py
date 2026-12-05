#!/usr/bin/env python3
"""gen.py <source-jpeg> <out-dir>: animated GIF + WebP samples from a real photo (realistic, hard-to-compress content)."""
import os
import sys
from PIL import Image, ImageFilter

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
W, H, N = 480, 640, 40
im = Image.open(src).convert("RGB")
sw, sh = im.size
frames = []
for i in range(N):
    # Pan across the photo, like a short clip.
    fx = (sw - 1200) * (i / (N - 1))
    f = im.crop((int(fx), 300, int(fx) + 1200, 300 + 1600)).resize((W, H), Image.BILINEAR)
    frames.append(f.filter(ImageFilter.GaussianBlur(1.2)))
pal = frames[0].quantize(colors=255, method=Image.Quantize.MEDIANCUT)
q = [pal if i == 0 else f.quantize(palette=pal, dither=Image.Dither.NONE) for i, f in enumerate(frames)]
q[0].save(os.path.join(out, "anim.gif"), save_all=True, append_images=q[1:], duration=100, loop=0, optimize=False, disposal=1)
frames[0].save(os.path.join(out, "anim.webp"), save_all=True, append_images=frames[1:], duration=100, loop=0, quality=80, method=4)
for n in ("anim.gif", "anim.webp"):
    print(n, os.path.getsize(os.path.join(out, n)))
