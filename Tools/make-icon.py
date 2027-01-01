#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow"]
# ///
"""Draws the app icon: a heartbeat that leaves a wake."""
import math
from pathlib import Path

from PIL import Image, ImageDraw

N, S = 1024, 3
TOP, BOTTOM = (0x0E, 0x9C, 0x9C), (0x08, 0x3F, 0x6B)


def mix(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def beat(t):
    bump = math.exp(-(((t - 0.47) / 0.15) ** 2))
    return 120 + 745 * t, 600 - 330 * bump * math.sin((t - 0.47) * 2 * math.pi * 2.3 + math.pi / 2) - 70 * t


# The gradient runs down and a little to the right.
small = Image.new("RGB", (256, 256))
for y in range(256):
    for x in range(256):
        small.putpixel((x, y), mix(TOP, BOTTOM, min(1, max(0, (x / 255 * 0.5 + y / 255) / 1.25))))
im = small.resize((N * S, N * S), Image.BICUBIC)
draw = ImageDraw.Draw(im)
for i in range(3001):
    t = i / 3000
    (x, y), r = beat(t), 7 + 37 * t**0.8
    draw.ellipse([(x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S], fill=mix((0x37, 0xC8, 0xB8), (255, 255, 255), min(1, t * 1.25)))
x, y = beat(1)
draw.ellipse([(x - 74) * S, (y - 74) * S, (x + 74) * S, (y + 74) * S], fill=(255, 255, 255))
im.resize((N, N), Image.LANCZOS).save(Path(__file__).resolve().parent.parent / "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
