#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
"""Compare the canvas pictures of wish and of ztk (tools/canvas-scenes.tcl).

Usage: python3 -I tools/canvas-pictures.py WISH_DIR ZTK_DIR

For each scene it prints the count of pixels that differ by more than 64
in a channel, the least count after a move of the ztk picture by up to
one pixel, that move, and the box of the dark pixels in each picture.
It needs Pillow.
"""
import os
import sys
from PIL import Image, ImageChops

a, b = sys.argv[1], sys.argv[2]
def ink(im):
    g = im.convert('L').point(lambda v: 255 if v < 200 else 0)
    return g.getbbox()
def bad(x, y):
    d = ImageChops.difference(x, y).convert('L').point(lambda v: 255 if v > 64 else 0)
    return d.histogram()[255]
print(f"{'scene':16} {'size':>9} {'diff':>5} {'best':>5} {'shift':>6}  wish-ink            ztk-ink")
for n in sorted(os.listdir(a)):
    pa, pb = os.path.join(a, n), os.path.join(b, n)
    if not os.path.exists(pb): print(n, 'missing'); continue
    x = Image.open(pa).convert('RGB'); y = Image.open(pb).convert('RGB')
    sz = f"{y.size[0]}x{y.size[1]}"
    if x.size != y.size: y = y.resize(x.size)
    d0 = bad(x, y); best = (d0, (0, 0))
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            if dx or dy:
                s = ImageChops.offset(y, dx, dy); k = bad(x, s)
                if k < best[0]: best = (k, (dx, dy))
    print(f"{n[:-4]:16} {sz:>9} {d0:5} {best[0]:5} {str(best[1]):>6}  {str(ink(x)):19} {ink(y)}")
