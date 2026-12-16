#!/usr/bin/env python3
"""Draws Sable Lightweight's icon master: the tile is itself a page, with a turned-down corner and the sable asleep on it.

Usage: python3 scripts/draw-lightweight-icon.py   (needs Pillow and NumPy)
Writes Assets/sable-lightweight-icon-1024.png. Then build the .icns on a Mac with:
  sh scripts/build-icon.sh Assets/sable-lightweight-icon-1024.png Assets/SableLightweight.icns master
The page keeps the macOS tile shape: since macOS 26, an icon of any other shape is boxed in a gray tile.
The sable is Sable's own simplified mark (Assets/sable-icon-small-mark.png), mirrored and recolored; nothing is generated.
"""
import pathlib
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

root = pathlib.Path(__file__).resolve().parent.parent
S, SS = 1024, 4            # canvas, supersampling
W = S * SS
PAPER = (0xF4, 0xF0, 0xE6)
SAGE = (0x50, 0x62, 0x57)  # the back of the page, shown by the turned corner
DEEP = (0x34, 0x49, 0x3D)  # the sable
RULE = (0xDD, 0xD8, 0xCC)
BEHIND = (0xC9, 0xD1, 0xCB)

def px(*values):
    return [round(v * SS) for v in values]

# A full-bleed sheet of paper: render-icon.swift trims it to the macOS tile shape (the master's tile spans 40 to 984).
icon = Image.new('RGBA', (W, W), PAPER + (255,))
draw = ImageDraw.Draw(icon)

# Faint ruled lines.
for y in range(300, 900, 64):
    draw.rectangle(px(150, y, 874, y + 3), fill=RULE + (255,))

# The top-right corner, turned down: what's beyond the fold shows pale, and the flap shows the page's sage back.
fold, right, top = 700, 984, 40
depth = right - fold
draw.polygon([tuple(px(fold, top - 60)), tuple(px(right + 60, top - 60)), tuple(px(right + 60, top + depth))], fill=BEHIND + (255,))
shadow = Image.new('L', (W, W), 0)
ImageDraw.Draw(shadow).polygon([tuple(px(fold, top)), tuple(px(right, top + depth)), tuple(px(fold + 10, top + depth + 12))], fill=110)
shadow = shadow.filter(ImageFilter.GaussianBlur(14 * SS))
icon.paste(Image.new('RGBA', (W, W), (60, 60, 50, 255)), (0, 0), shadow)
draw = ImageDraw.Draw(icon)
draw.polygon([tuple(px(fold, top)), tuple(px(right, top + depth)), tuple(px(fold, top + depth))], fill=SAGE + (255,))

# The sable, asleep on the page, facing left.
mark = ImageOps.mirror(Image.open(root / 'Assets/sable-icon-small-mark.png').convert('RGBA'))
alpha = np.array(mark)[..., 3]
ys, xs = np.where(alpha > 128)
mark = mark.crop((xs.min(), ys.min(), xs.max() + 1, ys.max() + 1))
pixels = np.array(mark).astype(float)
light = pixels[..., :3].mean(-1, keepdims=True) / 255
rgb = np.array(DEEP) * (1 - light) + np.array(PAPER) * light
mark = Image.fromarray(np.dstack([rgb, pixels[..., 3]]).astype(np.uint8), 'RGBA')
width = 660
height = round(width * mark.height / mark.width)
mark = mark.resize((width * SS, height * SS), Image.LANCZOS)
icon.alpha_composite(mark, tuple(px(512 - width / 2 - 10, 600 - height / 2)))

icon.resize((S, S), Image.LANCZOS).save(root / 'Assets/sable-lightweight-icon-1024.png')
print('Wrote Assets/sable-lightweight-icon-1024.png')
