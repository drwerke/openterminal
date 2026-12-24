#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Icone e schermate di avvio di OpenTerminal, disegnate da zero (serve Pillow).  make_icon.py cartella"""
import os
import sys
from PIL import Image, ImageDraw, ImageFilter

def art(size):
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
def icon(canvas, body, at, radius, shadow):
    """iOS 6 non arrotonda le app in /Applications: angoli e ombra vanno nel file, con le misure delle app di sistema."""
    k = 8                                   # bordi calcolati a 8 volte la misura
    mask = Image.new("L", (canvas[0] * k, canvas[1] * k), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [at[0] * k, at[1] * k, (at[0] + body) * k - 1, (at[1] + body) * k - 1], radius=radius * k, fill=255)
    result = Image.new("RGBA", canvas, (0, 0, 0, 0))
    if shadow:
        dark = Image.new("L", mask.size, 0)
        dark.paste(mask, (0, int(1.2 * shadow * k)))
        dark = dark.filter(ImageFilter.GaussianBlur(0.8 * shadow * k)).point(lambda v: v * 55 // 100)
        result.putalpha(dark.resize(canvas, Image.BOX))
    face = Image.new("RGBA", canvas, (18, 22, 30, 0))
    face.paste(art(body), at)
    face.putalpha(mask.resize(canvas, Image.BOX))
    return Image.alpha_composite(result, face)

for name, canvas, body, at, radius, shadow in (
        ("Icon", (59, 60), 57, (1, 0), 10, 1), ("Icon@2x", (118, 120), 114, (2, 1), 20, 2),
        ("Icon-72", (74, 76), 72, (1, 1), 12.6, 1), ("Icon-72@2x", (148, 152), 144, (2, 2), 25.2, 2),
        ("Icon-Small", (29, 29), 29, (0, 0), 5, 0), ("Icon-Small@2x", (58, 58), 58, (0, 0), 10, 0),
        ("Icon-Small-50", (50, 50), 48, (1, 1), 8.4, 0), ("Icon-Small-50@2x", (100, 100), 96, (2, 2), 16.8, 0)):
    icon(canvas, body, at, radius, shadow).save(os.path.join(out, name + ".png"), optimize=True)
# schermate di avvio: nere, come il terminale vuoto
for name, wh in (("Default", (320, 480)), ("Default@2x", (640, 960)), ("Default-568h@2x", (640, 1136)),
                 ("Default-Portrait~ipad", (768, 1004)), ("Default-Landscape~ipad", (1024, 748)),
                 ("Default-Portrait@2x~ipad", (1536, 2008)), ("Default-Landscape@2x~ipad", (2048, 1496))):
    Image.new("RGB", wh, (0, 0, 0)).save(os.path.join(out, name + ".png"), optimize=True)
