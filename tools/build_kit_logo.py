#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""build_kit_logo.py - logo copied from the reference cartoon whale.

Reference: round violet whale, blue spiky fountain crest on the head, two small
eyes, pink cheeks, wide grin with big rectangular teeth, small two-lobed tail,
short pectoral fin, thick dark outline.

Outputs: assets/kit-logo.png (512), kit-logo-64.png, kit-logo.ico.
ASCII source.
"""

from __future__ import annotations

import math
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")

BODY = (136, 122, 226, 255)      # violet body, close to the reference
BODY_SHADE = (118, 104, 208, 255)
CREST = (150, 200, 245, 255)     # light blue fountain crest
CREST_DARK = (86, 132, 190, 255)
BELLY = (244, 241, 255, 255)
OUTLINE = (24, 18, 36, 255)
WHITE = (255, 255, 255, 255)
PINK = (246, 178, 205, 255)
TILE = (250, 240, 214, 255)      # warm paper background like the reference
TILE_EDGE = (226, 210, 172, 255)


def draw_logo(size: int = 1024) -> Image.Image:
    s = size
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    ow = max(3, int(s * 0.012))

    # paper tile
    m = int(s * 0.02)
    d.rounded_rectangle((m, m, s - m, s - m), radius=int(s * 0.10), fill=TILE, outline=TILE_EDGE,
                        width=max(1, int(s * 0.004)))

    # ---- tail (two small lobes on the right)
    tail = [(int(s * 0.71), int(s * 0.55)), (int(s * 0.875), int(s * 0.455)),
            (int(s * 0.845), int(s * 0.575)), (int(s * 0.905), int(s * 0.665)),
            (int(s * 0.71), int(s * 0.665))]
    d.polygon(tail, fill=BODY, outline=OUTLINE)

    # ---- fountain crest: spiky plume on the head
    cx, cy = int(s * 0.43), int(s * 0.315)
    spikes = [(-0.075, -0.010, -0.055, -0.105), (-0.040, -0.022, -0.020, -0.140),
              (0.000, -0.026, 0.000, -0.155), (0.040, -0.022, 0.030, -0.135),
              (0.075, -0.010, 0.070, -0.100)]
    for x1, y1, x2, y2 in spikes:
        d.polygon([(cx + int(x1 * s), cy + int(y1 * s)),
                   (cx + int((x1 + x2) / 2 * s) + int(s * 0.012), cy + int((y1 + y2) / 2 * s)),
                   (cx + int(x2 * s), cy + int(y2 * s)),
                   (cx + int((x1 + x2) / 2 * s) - int(s * 0.012), cy + int((y1 + y2) / 2 * s))],
                  fill=CREST, outline=CREST_DARK)
    d.arc((cx - int(s * 0.085), cy - int(s * 0.035), cx + int(s * 0.085), cy + int(s * 0.030)),
          start=190, end=350, fill=CREST_DARK, width=max(2, int(s * 0.008)))

    # ---- body
    d.ellipse((int(s * 0.14), int(s * 0.36), int(s * 0.80), int(s * 0.86)),
              fill=BODY, outline=OUTLINE, width=ow)

    # belly
    d.ellipse((int(s * 0.26), int(s * 0.63), int(s * 0.72), int(s * 0.84)),
              fill=BELLY, outline=OUTLINE, width=max(2, int(s * 0.007)))

    # ---- grin with big rectangular teeth
    grin = (int(s * 0.17), int(s * 0.545), int(s * 0.66), int(s * 0.815))
    d.pieslice(grin, start=0, end=180, fill=WHITE, outline=OUTLINE, width=ow)
    t_top = int(s * 0.680)
    t_bottom = int(s * 0.740)
    tx0, tx1 = int(s * 0.200), int(s * 0.640)
    n_teeth = 5
    for i in range(n_teeth):
        left = tx0 + (tx1 - tx0) * i / n_teeth
        right = tx0 + (tx1 - tx0) * (i + 1) / n_teeth
        d.rectangle((left, t_top, right, t_bottom), fill=WHITE, outline=OUTLINE,
                    width=max(2, int(s * 0.007)))

    # ---- eyes (two small round, close together)
    for ex, ey, r in ((0.315, 0.505, 0.042), (0.415, 0.487, 0.038)):
        cxx, cyy, rr = int(s * ex), int(s * ey), int(s * r)
        d.ellipse((cxx - rr, cyy - rr, cxx + rr, cyy + rr), fill=WHITE, outline=OUTLINE, width=ow)
        pr = int(rr * 0.38)
        d.ellipse((cxx - pr + int(rr * 0.25), cyy - pr + int(rr * 0.1),
                   cxx + pr + int(rr * 0.25), cyy + pr + int(rr * 0.1)), fill=OUTLINE)

    # ---- cheeks
    for cx2, cy2 in ((0.255, 0.600), (0.500, 0.590)):
        rx, ry = int(s * 0.034), int(s * 0.023)
        x, y = int(s * cx2), int(s * cy2)
        d.ellipse((x - rx, y - ry, x + rx, y + ry), fill=PINK)

    # ---- pectoral fin (short curved stroke on the body)
    d.arc((int(s * 0.55), int(s * 0.66), int(s * 0.70), int(s * 0.78)), start=300, end=110,
          fill=OUTLINE, width=max(2, int(s * 0.008)))

    # ---- small bottom fin
    d.arc((int(s * 0.60), int(s * 0.80), int(s * 0.70), int(s * 0.90)), start=20, end=160,
          fill=OUTLINE, width=max(2, int(s * 0.008)))

    return img


def main() -> None:
    os.makedirs(ASSETS, exist_ok=True)
    big = draw_logo(1024)
    big.resize((512, 512), Image.LANCZOS).save(os.path.join(ASSETS, "kit-logo.png"))
    big.resize((64, 64), Image.LANCZOS).save(os.path.join(ASSETS, "kit-logo-64.png"))
    sizes = [16, 32, 48, 64, 128, 256]
    frames = [big.resize((n, n), Image.LANCZOS) for n in sizes]
    frames[-1].save(os.path.join(ASSETS, "kit-logo.ico"), format="ICO", sizes=[(n, n) for n in sizes])
    print("logo rebuilt")


if __name__ == "__main__":
    main()
