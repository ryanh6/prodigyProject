#!/usr/bin/env python3
"""Builds Gradation's tiles from Black and White's art (needs Pillow and numpy).

  python tools/make_gradation_tiles.py

Writes games/gradation/assets/tiles/tile_<colour>_<n>.png (colour: black, dark, light, white; n: 0-9) and
tile_<colour>_hidden.png. The blanks are Black and White's white and black tiles (the greys are its white tile
darkened); each number is cut out of its numbered tile by comparing it with the blank of the same colour, and the 9
is the 6 turned upside down. Light numbers go on black and dark grey tiles, dark numbers on light grey and white.
"""
import os
import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "games", "black_and_white", "assets", "tiles")
OUT = os.path.join(ROOT, "games", "gradation", "assets", "tiles")
GREYS = {"dark": 0.42, "light": 0.74}


def load(name):
    return np.asarray(Image.open(os.path.join(SRC, name + ".png")).convert("RGBA")).astype(np.float32)


def main():
    os.makedirs(OUT, exist_ok=True)
    black, white = load("tile_black_hidden"), load("tile_white_hidden")
    h, w = black.shape[:2]
    inner = np.zeros((h, w), np.float32)
    inner[int(h * .12):int(h * .9), int(w * .1):int(w * .9)] = 1   # drop stray specks near the edges
    masks = []
    for n in range(9):
        tile = load("tile_%d" % n)
        base = black if n % 2 == 0 else white
        diff = np.abs(tile[..., :3] - base[..., :3]).max(axis=2)
        masks.append(np.clip((diff - 40) / 60, 0, 1) * inner)
    masks.append(masks[6][::-1, ::-1])   # 9 = 6 upside down

    blanks = {"black": black, "white": white}
    for name, level in GREYS.items():
        grey = white.copy()
        grey[..., :3] *= level
        blanks[name] = grey
    for name, base in blanks.items():
        Image.fromarray(base.clip(0, 255).astype("uint8")).save(os.path.join(OUT, "tile_%s_hidden.png" % name))
        ink = white if name in ("black", "dark") else black
        for n, mask in enumerate(masks):
            m = mask[..., None]
            tile = base.copy()
            tile[..., :3] = base[..., :3] * (1 - m) + ink[..., :3] * m
            Image.fromarray(tile.clip(0, 255).astype("uint8")).save(os.path.join(OUT, "tile_%s_%d.png" % (name, n)))
    print("wrote %d tiles to %s" % (len(blanks) * (len(masks) + 1), OUT))


if __name__ == "__main__":
    main()
