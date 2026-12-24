#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Icone e schermate di avvio di OpenTerminal, disegnate da zero (serve Pillow).  make_icon.py cartella"""
import os
import sys
from PIL import Image, ImageDraw

def icon(size):
    n = 1024
    im = Image.new("RGB", (n, n))
    d = ImageDraw.Draw(im)
    for y in range(n):   # fondo sfumato ardesia
        k = y / n
        d.line([(0, y), (n, y)], fill=(int(58 - 40 * k), int(70 - 48 * k), int(92 - 62 * k)))
    d.rounded_rectangle([96, 144, 928, 880], radius=64, fill=(8, 12, 16), outline=(150, 165, 185), width=20)
    green = (80, 230, 140)
    d.line([(220, 330), (400, 470), (220, 610)], fill=green, width=76, joint="curve")
    for p in ((220, 330), (400, 470), (220, 610)):
        d.ellipse([p[0] - 38, p[1] - 38, p[0] + 38, p[1] + 38], fill=green)
    d.rounded_rectangle([480, 640, 780, 712], radius=24, fill=(235, 240, 245))
    return im.resize((size, size), Image.LANCZOS)

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
for name, size in (("Icon", 57), ("Icon@2x", 114), ("Icon-72", 72), ("Icon-72@2x", 144), ("Icon-Small", 29),
                   ("Icon-Small@2x", 58), ("Icon-Small-50", 50), ("Icon-Small-50@2x", 100)):
    icon(size).save(os.path.join(out, name + ".png"), optimize=True)
# schermate di avvio: nere, come il terminale vuoto
for name, wh in (("Default", (320, 480)), ("Default@2x", (640, 960)), ("Default-568h@2x", (640, 1136)),
                 ("Default-Portrait~ipad", (768, 1004)), ("Default-Landscape~ipad", (1024, 748)),
                 ("Default-Portrait@2x~ipad", (1536, 2008)), ("Default-Landscape@2x~ipad", (2048, 1496))):
    Image.new("RGB", wh, (0, 0, 0)).save(os.path.join(out, name + ".png"), optimize=True)
