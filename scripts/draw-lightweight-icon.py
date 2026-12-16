#!/usr/bin/env python3
"""Draws Sable Lightweight's icon master: the sable asleep on a page, on a sage tile.

Usage: python3 scripts/draw-lightweight-icon.py   (needs Pillow and NumPy)
Writes Assets/sable-lightweight-icon-1024.png. Then build the .icns on a Mac with:
  sh scripts/build-icon.sh Assets/sable-lightweight-icon-1024.png Assets/SableLightweight.icns master
The sable is Sable's own simplified mark (Assets/sable-icon-small-mark.png), mirrored and recolored; nothing is generated.
"""
import pathlib
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

root = pathlib.Path(__file__).resolve().parent.parent
S, SS = 1024, 4            # canvas, supersampling
W = S * SS
SAGE = (0x50, 0x62, 0x57)
DEEP = (0x34, 0x49, 0x3D)
PAGE = (0xF8, 0xF6, 0xF1)
FOLD = (0xDC, 0xD8, 0xCE)
LINE = (0xC4, 0xCC, 0xC6)

def px(*values):
    return [round(v * SS) for v in values]

# A full-bleed sage square: render-icon.swift trims it to the macOS tile shape.
icon = Image.new('RGBA', (W, W), SAGE + (255,))

# The page, with a soft shadow beneath it and a folded top-right corner.
# Its top edge sits well below the tile's: at 16 px the icon check samples the tile color just inside the top edge.
x0, y0, x1, y1, fold = 248, 224, 776, 880, 132
page = [(x0, y0), (x1 - fold, y0), (x1, y0 + fold), (x1, y1), (x0, y1)]
shadow = Image.new('L', (W, W), 0)
ImageDraw.Draw(shadow).polygon([(px(x)[0], px(y + 10)[0]) for x, y in page], fill=90)
shadow = shadow.filter(ImageFilter.GaussianBlur(18 * SS))
icon.paste(Image.new('RGBA', (W, W), (0, 0, 0, 255)), (0, 0), shadow)
draw = ImageDraw.Draw(icon)
draw.polygon([tuple(px(x, y)) for x, y in page], fill=PAGE + (255,))
draw.polygon([tuple(px(x1 - fold, y0)), tuple(px(x1 - fold, y0 + fold)), tuple(px(x1, y0 + fold))], fill=FOLD + (255,))

# Two lines of text, the first a heading.
for top, width, height in [(330, 250, 30), (394, 380, 22)]:
    draw.rounded_rectangle(px(308, top, 308 + width, top + height), radius=height * SS // 2, fill=LINE + (255,))

# The sable, asleep at the foot of the page, facing left.
mark = ImageOps.mirror(Image.open(root / 'Assets/sable-icon-small-mark.png').convert('RGBA'))
alpha = np.array(mark)[..., 3]
ys, xs = np.where(alpha > 128)
mark = mark.crop((xs.min(), ys.min(), xs.max() + 1, ys.max() + 1))
pixels = np.array(mark).astype(float)
light = pixels[..., :3].mean(-1, keepdims=True) / 255
rgb = np.array(DEEP) * (1 - light) + np.array(PAGE) * light
mark = Image.fromarray(np.dstack([rgb, pixels[..., 3]]).astype(np.uint8), 'RGBA')
width = 448
height = round(width * mark.height / mark.width)
mark = mark.resize((width * SS, height * SS), Image.LANCZOS)
icon.alpha_composite(mark, tuple(px(512 - width / 2, 830 - height)))

icon.resize((S, S), Image.LANCZOS).save(root / 'Assets/sable-lightweight-icon-1024.png')
print('Wrote Assets/sable-lightweight-icon-1024.png')
