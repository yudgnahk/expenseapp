"""Draws the placeholder app icon: five tally marks, the oldest way to keep an account. Run: python3 scripts/make-icon.py"""
from math import hypot
from pathlib import Path

from PIL import Image, ImageDraw

SIZE, SCALE = 1024, 4
OUT = Path(__file__).parent.parent / "App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
TOP, BOTTOM, MARK, SLASH = (16, 122, 86), (6, 74, 58), (255, 250, 235), (255, 196, 61)

side = SIZE * SCALE
image = Image.new("RGB", (side, side))
draw = ImageDraw.Draw(image)
for y in range(side):
    t = y / side
    draw.line([(0, y), (side, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))


def stroke(x0, y0, x1, y1, width, color):
    """A line with round ends, in 0...1 units."""
    a, b, r = (x0 * side, y0 * side), (x1 * side, y1 * side), width * side / 2
    length = hypot(b[0] - a[0], b[1] - a[1])
    nx, ny = (a[1] - b[1]) / length * r, (b[0] - a[0]) / length * r
    draw.polygon([(a[0] + nx, a[1] + ny), (b[0] + nx, b[1] + ny), (b[0] - nx, b[1] - ny), (a[0] - nx, a[1] - ny)], fill=color)
    for x, y in (a, b):
        draw.ellipse([x - r, y - r, x + r, y + r], fill=color)


for x in (0.29, 0.43, 0.57, 0.71):
    stroke(x, 0.28, x, 0.72, 0.075, MARK)
stroke(0.19, 0.64, 0.81, 0.36, 0.075, SLASH)
image.resize((SIZE, SIZE), Image.LANCZOS).save(OUT, optimize=True)
