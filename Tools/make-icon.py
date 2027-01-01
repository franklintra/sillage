#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow"]
# ///
"""Draws the app icon: the wake of a boat, seen from above."""
from pathlib import Path

from PIL import Image, ImageDraw

N, S = 1024, 3
im = Image.new("RGB", (1, N * S))
for y in range(N * S):
    t = y / (N * S)
    im.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip((8, 46, 74), (14, 118, 146))))
im = im.resize((N * S, N * S))
draw = ImageDraw.Draw(im)


def curve(spread, top, width, colour):
    for side in (-1, 1):
        points = []
        for i in range(400):
            t = i / 399
            points.append(((512 + side * spread * t**1.5) * S, (top + (1000 - top) * t) * S))
        for i, (x, y) in enumerate(points):
            r = width * S * (0.35 + 0.65 * i / 399) / 2
            draw.ellipse((x - r, y - r, x + r, y + r), fill=colour)


curve(400, 300, 46, (72, 170, 194))
curve(235, 330, 46, (140, 212, 226))
curve(85, 360, 46, (226, 246, 249))
x, y = 512 * S, 235 * S
draw.polygon([(x, y - 120 * S), (x + 62 * S, y + 30 * S), (x + 44 * S, y + 105 * S), (x - 44 * S, y + 105 * S), (x - 62 * S, y + 30 * S)], fill=(255, 255, 255))
im.resize((N, N), Image.LANCZOS).save(Path(__file__).resolve().parent.parent / "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
