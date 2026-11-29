#!/usr/bin/env python3
"""Generate the addon's bitmap assets from scratch.

    python3 tools/make_assets.py            # needs numpy and Pillow

Writes into demo/addons/pcgodot/resources:

* bluenoise256.png  A 256 x 256 progressive blue-noise ordering made with the
  void-and-cluster method. Every pixel holds its rank (0..65535) in the red
  (high byte) and green (low byte) channels; blue repeats the low byte with its
  bits reversed and alpha is opaque. Sample Points sorts pixels by
  (red << 16) + green * 256 + blue, so the first N pixels in that order are N
  well-spread positions in the unit square.
* arrow_down.png / arrow_up.png  The chevrons on a node's "show more inputs" row.

The output is deterministic (fixed seed).
"""
import os

import numpy as np
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(__file__), "..", "demo", "addons", "pcgodot", "resources")
SIZE = 256
SIGMA = 1.9
REACH = 7  # kernel half-width in pixels (about 3.7 sigma)
SEED = 20260


def blue_noise_ranks():
    rng = np.random.default_rng(SEED)
    axis = np.arange(-REACH, REACH + 1)
    kernel = np.exp(-(axis[:, None] ** 2 + axis[None, :] ** 2) / (2.0 * SIGMA * SIGMA))
    total = SIZE * SIZE

    energy = np.zeros((SIZE, SIZE))
    filled = np.zeros((SIZE, SIZE), dtype=bool)

    def splat(index, sign):
        y, x = divmod(int(index), SIZE)
        rows = (y + axis) % SIZE
        cols = (x + axis) % SIZE
        energy[np.ix_(rows, cols)] += sign * kernel

    def put(index):
        filled.flat[index] = True
        splat(index, 1.0)

    def take(index):
        filled.flat[index] = False
        splat(index, -1.0)

    def tightest_cluster():
        return int(np.where(filled, energy, -np.inf).argmax())

    def largest_void():
        return int(np.where(filled, np.inf, energy).argmin())

    # Start from random points and even them out: move the most crowded point
    # into the emptiest spot until that no longer changes anything.
    start = total // 10
    for index in rng.choice(total, size=start, replace=False):
        put(index)
    while True:
        crowded = tightest_cluster()
        take(crowded)
        empty = largest_void()
        put(empty)
        if empty == crowded:
            break

    ranks = np.full(total, -1, dtype=np.int64)
    seed_pattern = filled.copy()
    seed_energy = energy.copy()

    # Ranks below the starting count: peel points off, most crowded first. As
    # the pattern thins out, a fixed kernel stops seeing the neighbours, so the
    # kernel is widened to match the spacing every time the count halves.
    wrapped = np.minimum(np.arange(SIZE), SIZE - np.arange(SIZE))
    dist_sq = wrapped[:, None] ** 2 + wrapped[None, :] ** 2
    wide = None
    next_refresh = start
    for rank in range(start - 1, -1, -1):
        count = rank + 1
        if count <= next_refresh:
            sigma = max(SIGMA, min(0.55 * SIZE / np.sqrt(count), SIZE / 5.0))
            wide = np.exp(-dist_sq / (2.0 * sigma * sigma))
            energy[:] = np.real(np.fft.ifft2(np.fft.fft2(filled.astype(float)) * np.fft.fft2(wide)))
            next_refresh = count // 2
        index = tightest_cluster()
        filled.flat[index] = False
        y, x = divmod(index, SIZE)
        energy -= np.roll(np.roll(wide, y, axis=0), x, axis=1)
        ranks[index] = rank

    # Remaining ranks: keep filling the emptiest spot.
    filled[:] = seed_pattern
    energy[:] = seed_energy
    for rank in range(start, total):
        index = largest_void()
        put(index)
        ranks[index] = rank

    assert sorted(ranks.tolist()) == list(range(total))
    return ranks.reshape(SIZE, SIZE)


def reverse_bits(values):
    out = np.zeros_like(values)
    for bit in range(8):
        out |= ((values >> bit) & 1) << (7 - bit)
    return out


def write_blue_noise():
    ranks = blue_noise_ranks()
    low = (ranks & 255).astype(np.uint8)
    pixels = np.zeros((SIZE, SIZE, 4), dtype=np.uint8)
    pixels[..., 0] = (ranks >> 8).astype(np.uint8)
    pixels[..., 1] = low
    pixels[..., 2] = reverse_bits(low)
    pixels[..., 3] = 255
    Image.fromarray(pixels, "RGBA").save(os.path.join(OUT, "bluenoise256.png"), optimize=True)


def write_arrows():
    width, height, scale = 40, 8, 8
    for name, down in (("arrow_down.png", True), ("arrow_up.png", False)):
        big = Image.new("RGBA", (width * scale, height * scale), (0, 0, 0, 0))
        draw = ImageDraw.Draw(big)
        mid = width * scale // 2
        half = 9 * scale
        top, bottom = 1.5 * scale, (height - 1.5) * scale
        tip, wings = (bottom, top) if down else (top, bottom)
        draw.line([(mid - half, wings), (mid, tip), (mid + half, wings)], fill=(222, 226, 232, 255), width=int(1.6 * scale), joint="curve")
        big.resize((width, height), Image.LANCZOS).save(os.path.join(OUT, name), optimize=True)


if __name__ == "__main__":
    write_arrows()
    write_blue_noise()
    print("assets written to", os.path.normpath(OUT))
