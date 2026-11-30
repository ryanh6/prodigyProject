#!/usr/bin/env python3
"""Shrinks PNG artwork to the size it is actually shown at.

Full-size art is the main cost of adding games: a card displayed 170 px tall but
stored at 1400 px costs about 16x the memory and download size for no visible gain.
Run this on a game's art before committing it.

  python tools/shrink_art.py games/my_game/assets --max-height 512
  python tools/shrink_art.py games/my_game/assets/cards/*.png --max-height 512 --dry-run
  python tools/shrink_art.py assets/shared/players --max-size 448

Rules of thumb (Godot scales the UI with the window, so allow some headroom):
  stored size  ~  2-3 x the largest size it is shown at on the 1280x720 design canvas.
Pictures are only ever made smaller, never enlarged. Transparency is handled
correctly, and the aspect ratio is kept (so layouts that depend on it don't move).
Godot re-imports a changed file automatically; the .import file is left alone.

Needs Pillow:  pip install pillow
"""
import argparse
import os
import sys

from PIL import Image


def fit(size, max_w, max_h):
    w, h = size
    scale = min(max_w / w if max_w else 1.0, max_h / h if max_h else 1.0, 1.0)
    return max(1, round(w * scale)), max(1, round(h * scale))


def collect(paths):
    for path in paths:
        if os.path.isdir(path):
            for root, _dirs, files in os.walk(path):
                for name in sorted(files):
                    if name.lower().endswith(".png"):
                        yield os.path.join(root, name)
        elif path.lower().endswith(".png"):
            yield path


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("paths", nargs="+", help="PNG files and/or folders (searched recursively)")
    parser.add_argument("--max-height", type=int, default=0, help="longest allowed height in pixels")
    parser.add_argument("--max-width", type=int, default=0, help="longest allowed width in pixels")
    parser.add_argument("--max-size", type=int, default=0, help="longest allowed side (width or height)")
    parser.add_argument("--dry-run", action="store_true", help="only report what would change")
    args = parser.parse_args()
    if not (args.max_height or args.max_width or args.max_size):
        parser.error("give --max-height, --max-width or --max-size")
    max_w = args.max_size or args.max_width
    max_h = args.max_size or args.max_height

    before_total = after_total = 0
    for path in collect(args.paths):
        before = os.path.getsize(path)
        with Image.open(path) as image:
            image.load()
            new_size = fit(image.size, max_w, max_h)
            if new_size == image.size:
                # Already small enough; still try a smaller encoding.
                resized = image
            else:
                resized = image.resize(new_size, Image.LANCZOS)
            if args.dry_run:
                print(f"{path}: {image.size} -> {new_size}")
                continue
            tmp = path + ".tmp.png"
            resized.save(tmp, format="PNG", optimize=True, compress_level=9)
        after = os.path.getsize(tmp)
        if after < before:
            os.replace(tmp, path)
        else:
            os.remove(tmp)
            after = before
        before_total += before
        after_total += after
        print(f"{path}: {before / 1024:.0f} KB -> {after / 1024:.0f} KB  ({new_size[0]}x{new_size[1]})")
    if not args.dry_run:
        print(f"total: {before_total / 1024 / 1024:.2f} MB -> {after_total / 1024 / 1024:.2f} MB")


if __name__ == "__main__":
    sys.exit(main())
