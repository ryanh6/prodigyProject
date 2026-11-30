#!/usr/bin/env python3
"""Cuts a game's picker thumbnail out of its backdrop.

A game with a backdrop (game.tres: backdrop_path) shows a close-up of it in the
picker, and clicking the game zooms from that close-up into the full picture.
The close-up is `thumbnail_region` in game.tres (fractions of the backdrop:
x, y, width, height, each 0..1). This reads both, crops the backdrop to the
region and writes games/<id>/thumbnail.png, so the thumbnail and the zoom always
agree. Run it again whenever the backdrop or the region changes.

  python tools/make_thumbnail.py games/middle_race
  python tools/make_thumbnail.py games/middle_race --width 356 --dry-run

The picker's picture frame is 178x108 on the 1280x720 canvas, so a region about
1.65 times as wide as it is tall (in pixels) fills it without trimming; the
default width (356) is twice the frame. Godot re-imports the changed file itself.

Needs Pillow:  pip install pillow
"""
import argparse
import os
import re
import sys

from PIL import Image

FRAME_ASPECT = 178 / 108


def read_descriptor(game_dir):
    path = os.path.join(game_dir, "game.tres")
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    backdrop = re.search(r'^backdrop_path\s*=\s*"([^"]*)"', text, re.M)
    region = re.search(r"^thumbnail_region\s*=\s*Rect2\(([^)]*)\)", text, re.M)
    if not backdrop or not backdrop.group(1):
        sys.exit(f"{path} has no backdrop_path")
    if not region:
        sys.exit(f"{path} has no thumbnail_region (the whole backdrop would be the thumbnail)")
    numbers = [float(part) for part in region.group(1).split(",")]
    uses_thumbnail = 'path="res://%s/thumbnail.png"' % os.path.relpath(game_dir, project_root()).replace(os.sep, "/") in text
    return backdrop.group(1), numbers, uses_thumbnail


def project_root():
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("game_dir", help="the game's folder, e.g. games/middle_race")
    parser.add_argument("--width", type=int, default=356, help="thumbnail width in pixels (default 356)")
    parser.add_argument("--dry-run", action="store_true", help="say what would be written, write nothing")
    args = parser.parse_args()

    game_dir = os.path.abspath(args.game_dir)
    res_path, (x, y, w, h), uses_thumbnail = read_descriptor(game_dir)
    if not res_path.startswith("res://"):
        sys.exit(f"backdrop_path should be a res:// path, not {res_path}")
    source = os.path.join(project_root(), res_path[len("res://"):])
    picture = Image.open(source)
    pw, ph = picture.size
    box = (round(x * pw), round(y * ph), round((x + w) * pw), round((y + h) * ph))
    if box[0] < 0 or box[1] < 0 or box[2] > pw or box[3] > ph or box[2] <= box[0] or box[3] <= box[1]:
        sys.exit(f"thumbnail_region {x, y, w, h} isn't inside the {pw}x{ph} backdrop")
    crop_w, crop_h = box[2] - box[0], box[3] - box[1]
    aspect = crop_w / crop_h
    size = (args.width, max(1, round(args.width / aspect)))
    target = os.path.join(game_dir, "thumbnail.png")
    print(f"{res_path}: {pw}x{ph}, region {box} ({crop_w}x{crop_h}, zoom {pw / crop_w:.2f}x) -> {target} {size[0]}x{size[1]}")
    if abs(aspect - FRAME_ASPECT) / FRAME_ASPECT > 0.05:
        print(f"  note: the region is {aspect:.2f} wide for its height; the picker frame is {FRAME_ASPECT:.2f}, "
              "so the picker trims its edges (the zoom still starts from what shows)")
    if not uses_thumbnail:
        print("  note: game.tres doesn't use this thumbnail.png yet; point its `thumbnail` at it")
    if args.dry_run:
        return
    picture.convert("RGB").crop(box).resize(size, Image.LANCZOS).save(target, optimize=True)


if __name__ == "__main__":
    main()
