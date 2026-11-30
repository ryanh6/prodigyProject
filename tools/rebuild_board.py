#!/usr/bin/env python3
"""Rebuilds games/middle_race/assets/gameBoard.png with narrow START / GOAL end cells and wider spaces.

    python3 tools/rebuild_board.py games/middle_race/assets_source/gameBoard_29_spaces_v1.png \\
                                   games/middle_race/assets/gameBoard.png

The input is the 29-space board art (the felt table with the grid, START, 1..29 and GOAL already
drawn at the layout recorded under "source grid" below). The old grid is inpainted away, then the
grid is redrawn with narrow START and GOAL end cells whose letters are stacked top to bottom, each
turned a quarter turn clockwise (as on the show's board). The width that frees up goes to the 29
numbered spaces. The source lettering is carried over rather than re-typeset: each number is moved
to the centre of its wider space, and each START / GOAL letter is cut out, turned and restacked.

The numbers under "new grid" must match the constants at the top of
games/middle_race/ui/track_view.gd.
"""
import sys
import cv2
import numpy as np
from PIL import Image, ImageDraw

SPACES = 29
LINE = (240, 248, 243)

# --- source grid (pixels of the input image) ---
OLD_GRID_TOP, OLD_GRID_BOTTOM = 253, 455
# Vertical lines of the source: START | 1 .. 29 | GOAL (left edge of START, then every divider).
OLD_EDGES = [79, 205, 261, 316, 373, 428, 484, 539, 595, 651, 706, 761, 817, 873, 928, 984, 1039,
             1094, 1150, 1205, 1261, 1317, 1373, 1429, 1483, 1539, 1595, 1651, 1707, 1763, 1819, 1943]
OLD_LABEL_ROWS = (OLD_GRID_BOTTOM - 48, OLD_GRID_BOTTOM - 6)   # where the text sits in each cell

# --- new grid ---
NEW_GRID_TOP, NEW_GRID_BOTTOM = OLD_GRID_TOP, OLD_GRID_BOTTOM   # spaces keep their height
START_LEFT, GOAL_RIGHT = 79.0, 1943.5     # same outer edges as the original grid
END_WIDTH = 48.0                       # width of the START and the GOAL cell
FIRST_LEFT, GOAL_LEFT = START_LEFT + END_WIDTH, GOAL_RIGHT - END_WIDTH
END_LETTER_SCALE = 1.35                # START / GOAL letters are drawn this much larger
END_LETTER_GAP = 9                     # pixels between stacked letters
LINE_THICKNESS = 2.3


def main(src_path, out_path):
    src = np.array(Image.open(src_path).convert("RGBA")).astype(np.float32)
    h, w = src.shape[:2]
    rgb = src[:, :, :3]
    lum = rgb.mean(axis=2)
    top, bottom = OLD_GRID_TOP, OLD_GRID_BOTTOM

    # 1. Felt without the grid: inpaint the old lines (with a generous margin for their soft
    # edges) and the bright pixels of the labels.
    mask = np.zeros((h, w), np.uint8)
    for x in OLD_EDGES:
        mask[top - 9:bottom + 10, int(x) - 9:int(x) + 10] = 1
    mask[top - 9:top + 10, OLD_EDGES[0] - 9:OLD_EDGES[-1] + 10] = 1
    mask[bottom - 9:bottom + 10, OLD_EDGES[0] - 9:OLD_EDGES[-1] + 10] = 1
    glyphs = np.zeros((h, w), np.uint8)
    glyphs[OLD_LABEL_ROWS[0] - 4:OLD_LABEL_ROWS[1] + 4, OLD_EDGES[0]:OLD_EDGES[-1]] = 1
    glyphs[lum < 90] = 0
    mask |= cv2.dilate(glyphs, np.ones((9, 9), np.uint8))
    clean_rgb = cv2.inpaint(rgb.astype(np.uint8), mask * 255, 6, cv2.INPAINT_TELEA).astype(np.float32)
    out = src.copy()
    out[:, :, :3] = clean_rgb

    # 2. Label coverage (0..1 white-ness over the felt), read from the source text.
    white = np.array(LINE, np.float32)
    denom = np.maximum(white - clean_rgb, 1.0)
    coverage = np.clip(((rgb - clean_rgb) / denom).mean(axis=2), 0, 1)
    coverage[lum < 40] = 0
    rows = slice(*OLD_LABEL_ROWS)

    def label_window(index):
        """Coverage of the text window of source cell `index`, clear of its grid lines."""
        x0, x1 = OLD_EDGES[index] + 6, OLD_EDGES[index + 1] - 5
        cov = coverage[rows, x0:x1].copy()
        cov[cov < 0.04] = 0
        return cov

    def tight(cov):
        r = np.where(cov.max(axis=1) > 0.15)[0]
        c = np.where(cov.max(axis=0) > 0.15)[0]
        return cov[r.min():r.max() + 1, c.min():c.max() + 1], r.min()

    def letters(cov, count):
        """Cuts a word's coverage into its `count` letters, left to right. Each letter is a
        connected blob of solid ink (found at a rising threshold until the count matches, since
        the font kerns some pairs so close that their soft edges touch); the faint edge pixels
        around a blob go with it."""
        cov, _ = tight(cov)
        for threshold in (0.3, 0.4, 0.5, 0.6, 0.7):
            solid = (cov > threshold).astype(np.uint8)
            n, labels = cv2.connectedComponents(solid)
            # a letter's own bits (an i-dot, say) are not expected; the count must match exactly
            if n - 1 == count:
                break
        else:
            raise SystemExit(f"could not split the word into {count} letters (found {n - 1})")
        owner = np.zeros(cov.shape, np.int32)       # which letter each inked pixel belongs to
        best = np.full(cov.shape, np.inf, np.float32)
        for k in range(1, n):
            dist = cv2.distanceTransform((labels != k).astype(np.uint8), cv2.DIST_L2, 3)
            closer = dist < best
            owner[closer], best[closer] = k, dist[closer]
        order = sorted(range(1, n), key=lambda k: np.where(labels == k)[1].min())
        pieces = []
        for k in order:
            piece = np.where((owner == k) & (cov > 0.04), cov, 0.0)
            columns = np.where(piece.max(axis=0) > 0.04)[0]
            rows_ = np.where(piece.max(axis=1) > 0.04)[0]
            pieces.append(piece[rows_.min():rows_.max() + 1, columns.min():columns.max() + 1])
        return pieces

    def paint(cov, left, top_):
        height, width = cov.shape
        dst = out[top_:top_ + height, left:left + width, :3]
        out[top_:top_ + height, left:left + width, :3] = dst * (1 - cov[..., None]) + white * cov[..., None]

    # 3. New cell edges, then the text.
    space_w = (GOAL_LEFT - FIRST_LEFT) / SPACES
    edges = [START_LEFT, FIRST_LEFT] + [FIRST_LEFT + space_w * i for i in range(1, SPACES + 1)] + [GOAL_RIGHT]

    shift = NEW_GRID_BOTTOM - OLD_GRID_BOTTOM
    for space in range(1, SPACES + 1):          # numbers: same size, centred in the wider space
        cov, row = tight(label_window(space))
        centre = (edges[space] + edges[space + 1]) / 2.0
        paint(cov, int(round(centre - cov.shape[1] / 2.0)), OLD_LABEL_ROWS[0] + int(row) + shift)

    def stack(old_index, count, new_left, new_right):  # START / GOAL: stacked, each letter turned clockwise
        pieces = []
        for glyph in letters(label_window(old_index), count):
            image = Image.fromarray((glyph * 255).astype(np.uint8), "L")
            image = image.resize((round(image.width * END_LETTER_SCALE), round(image.height * END_LETTER_SCALE)), Image.LANCZOS)
            pieces.append(np.array(image.rotate(-90, expand=True)).astype(np.float32) / 255.0)
        total = sum(p.shape[0] for p in pieces) + END_LETTER_GAP * (len(pieces) - 1)
        y = int(round((NEW_GRID_TOP + NEW_GRID_BOTTOM - total) / 2.0))
        centre = (new_left + new_right) / 2.0
        for piece in pieces:
            paint(piece, int(round(centre - piece.shape[1] / 2.0)), y)
            y += piece.shape[0] + END_LETTER_GAP

    stack(0, 5, edges[0], edges[1])
    stack(len(OLD_EDGES) - 2, 4, edges[-2], edges[-1])

    # 4. Grid lines, drawn 4x and averaged down for smooth edges.
    s = 4
    layer = Image.new("L", (w * s, h * s), 0)
    draw = ImageDraw.Draw(layer)
    thick = LINE_THICKNESS * s
    for x in edges:
        draw.rectangle([x * s - thick / 2, NEW_GRID_TOP * s - thick / 2, x * s + thick / 2, NEW_GRID_BOTTOM * s + thick / 2], fill=255)
    for y in (NEW_GRID_TOP, NEW_GRID_BOTTOM):
        draw.rectangle([edges[0] * s - thick / 2, y * s - thick / 2, edges[-1] * s + thick / 2, y * s + thick / 2], fill=255)
    lines = np.array(layer.resize((w, h), Image.LANCZOS)).astype(np.float32)[..., None] / 255.0
    out[:, :, :3] = out[:, :, :3] * (1 - lines) + white * lines

    Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGBA").save(out_path, optimize=True)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
