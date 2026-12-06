#!/usr/bin/env python3
"""Rasterise the PCGODOT icon from the shapes in docs/images/icon.svg.

    python3 tools/make_icon.py            # needs Pillow

Writes docs/images/icon.png (256 x 256) and docs/store/icon.png (512 x 512).
Asset listings take a png or jpg icon, so these are the same icon as the SVG.
Keep the numbers below in step with docs/images/icon.svg.
"""
import os

from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TILE = (0x12, 0x9A, 0x82, 255)
WHITE = (255, 255, 255, 255)
SUPERSAMPLE = 4
WIRE_WIDTH = 1.3
# Circles as (centre x, centre y, radius) in the SVG's 16 x 16 box: the pin the
# wire leaves, the point it reaches, and the points scattered around that one.
DOTS = [(4.6, 5.0, 1.5), (10.5, 10.0, 1.45), (12.9, 7.2, 0.95), (12.6, 12.5, 0.95), (8.3, 12.7, 0.75)]


def bezier(p0, p1, p2, p3, steps=48):
    points = []
    for i in range(steps + 1):
        t = i / steps
        a, b, c, d = (1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t * t, t ** 3
        points.append((a * p0[0] + b * p1[0] + c * p2[0] + d * p3[0], a * p0[1] + b * p1[1] + c * p2[1] + d * p3[1]))
    return points


def draw(size):
    unit = size * SUPERSAMPLE / 16.0
    image = Image.new("RGBA", (size * SUPERSAMPLE, size * SUPERSAMPLE), (0, 0, 0, 0))
    pen = ImageDraw.Draw(image)
    pen.rounded_rectangle((1 * unit, 1 * unit, 15 * unit, 15 * unit), radius=3 * unit, fill=TILE)

    # M5.2 5 h1.8 c2 0 1 5 3 5, drawn as a dense run of dots so the caps are round.
    wire = [(5.2, 5.0), (7.0, 5.0)] + bezier((7.0, 5.0), (9.0, 5.0), (8.0, 10.0), (10.0, 10.0))[1:]
    half = WIRE_WIDTH * unit / 2
    for (x0, y0), (x1, y1) in zip(wire, wire[1:]):
        count = max(2, int(((x1 - x0) ** 2 + (y1 - y0) ** 2) ** 0.5 * unit / 2))
        for i in range(count + 1):
            x = (x0 + (x1 - x0) * i / count) * unit
            y = (y0 + (y1 - y0) * i / count) * unit
            pen.ellipse((x - half, y - half, x + half, y + half), fill=WHITE)

    for cx, cy, radius in DOTS:
        pen.ellipse(((cx - radius) * unit, (cy - radius) * unit, (cx + radius) * unit, (cy + radius) * unit), fill=WHITE)
    return image.resize((size, size), Image.LANCZOS)


if __name__ == "__main__":
    for relative, size in (("docs/images/icon.png", 256), ("docs/store/icon.png", 512)):
        path = os.path.normpath(os.path.join(ROOT, relative))
        draw(size).save(path)
        print(path)
