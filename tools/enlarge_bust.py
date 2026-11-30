#!/usr/bin/env python3
"""Enlarges the part of a role token that sits above its pedestal, leaving the pedestal untouched.

    python3 tools/enlarge_bust.py games/middle_race/assets/tokens/quick.png --cut 193 --factor 1.28

--cut     first row of the pedestal's top slab (rows above it are the bust)
--factor  how much bigger the bust becomes; proportions are kept (uniform scale)

The bust is scaled about the point where it meets the pedestal (centre of the pedestal, at the
cut row), so it stays seated and just grows upwards and sideways. Run it once per token: it
changes the file in place. Needs Pillow.
"""
import argparse
import numpy as np
from PIL import Image


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("token")
    ap.add_argument("--cut", type=int, required=True)
    ap.add_argument("--factor", type=float, required=True)
    args = ap.parse_args()

    image = Image.open(args.token).convert("RGBA")
    w, h = image.size
    alpha = np.array(image)[:, :, 3] > 128
    foot = np.where(alpha[h - 12])[0]                    # pedestal centre, from its base
    cx = (foot.min() + foot.max() + 1) / 2.0

    # Bust: everything above the cut, scaled about (cx, cut). Premultiplied so edges stay clean.
    upper = image.crop((0, 0, w, args.cut)).convert("RGBa")
    f = args.factor
    big = upper.resize((round(w * f), round(args.cut * f)), Image.LANCZOS)
    left, top = round(cx - cx * f), round(args.cut - args.cut * f)
    layer = Image.new("RGBa", (w, h), (0, 0, 0, 0))
    layer.paste(big, (left, top))
    layer = layer.crop((0, 0, w, args.cut))
    bust = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    bust.paste(layer.convert("RGBA"), (0, 0))

    # Pedestal: the original rows from the cut down, unchanged.
    bust.paste(image.crop((0, args.cut, w, h)), (0, args.cut))
    ys = np.where(np.array(bust)[:, :, 3] > 0)[0]
    assert ys.min() >= 0
    left_edge = np.where(np.array(bust)[:, :, 3].max(axis=0) > 0)[0]
    print(f"{args.token}: top row {ys.min()}, art spans x {left_edge.min()}..{left_edge.max()} of {w}")
    bust.save(args.token, optimize=True)


if __name__ == "__main__":
    main()
