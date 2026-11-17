#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""build_kit_logo.py - cartoon logo for the kiberkit.

Style follows the reference pictures: rounded purple whale with a big friendly
grin, visible teeth, round eyes, pink cheeks, two-lobed tail and a small water
fountain on the head.

Outputs:
  assets/kit-logo.png      512x512 tile
  assets/kit-logo-64.png   favicon
  assets/kit-logo.ico      multi-size icon
ASCII source.
"""

from __future__ import annotations

import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")

BODY = (124, 92, 255, 255)
BODY_DARK = (96, 68, 220, 255)
BELLY = (237, 233, 255, 255)
OUTLINE = (27, 16, 51, 255)
WHITE = (255, 255, 255, 255)
PINK = (255, 170, 200, 255)
WATER = (150, 205, 255, 255)
WATER_DARK = (96, 150, 230, 255)
TILE = (21, 27, 43, 255)
TILE_EDGE = (42, 51, 80, 255)


def draw_logo(size: int = 1024) -> Image.Image:
    s = size
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    ow = max(2, int(s * 0.011))  # outline width

    m = int(s * 0.02)
    d.rounded_rectangle((m, m, s - m, s - m), radius=int(s * 0.20), fill=TILE, outline=TILE_EDGE,
                        width=max(1, int(s * 0.005)))

    # ---- tail (two lobes), behind the body
    tail = [(int(s * 0.70), int(s * 0.60)), (int(s * 0.90), int(s * 0.47)),
            (int(s * 0.86), int(s * 0.60)), (int(s * 0.94), int(s * 0.73)),
            (int(s * 0.70), int(s * 0.66))]
    d.polygon(tail, fill=BODY, outline=OUTLINE)
    for i in range(len(tail)):
        pass

    # ---- fountain on the head
    fx, fy = int(s * 0.44), int(s * 0.30)
    for dx, dy, r in ((0.00, -0.070, 0.016), (-0.045, -0.035, 0.012), (0.045, -0.035, 0.012),
                      (-0.080, 0.000, 0.009), (0.080, 0.000, 0.009), (-0.030, 0.010, 0.008),
                      (0.030, 0.010, 0.008)):
        cx, cy, rr = int(fx + dx * s), int(fy + dy * s), int(r * s)
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=WATER, outline=WATER_DARK,
                  width=max(1, int(s * 0.005)))
    d.arc((fx - int(s * 0.09), fy - int(s * 0.03), fx + int(s * 0.09), fy + int(s * 0.06)),
          start=200, end=340, fill=WATER_DARK, width=max(1, int(s * 0.006)))

    # ---- body
    body = (int(s * 0.14), int(s * 0.40), int(s * 0.78), int(s * 0.88))
    d.ellipse(body, fill=BODY, outline=OUTLINE, width=ow)

    # belly
    d.ellipse((int(s * 0.30), int(s * 0.66), int(s * 0.72), int(s * 0.87)), fill=BELLY,
              outline=OUTLINE, width=max(1, int(s * 0.007)))

    # ---- grin: white smile area with short teeth
    grin = (int(s * 0.21), int(s * 0.585), int(s * 0.60), int(s * 0.80))
    d.pieslice(grin, start=0, end=180, fill=WHITE, outline=OUTLINE, width=ow)
    teeth_y = int(s * 0.690)
    teeth_bottom = int(s * 0.755)
    x0, x1 = int(s * 0.245), int(s * 0.565)
    steps = 6
    for i in range(1, steps):
        x = x0 + (x1 - x0) * i / steps
        d.line((x, teeth_y, x, teeth_bottom), fill=OUTLINE, width=max(1, int(s * 0.006)))
    d.line((x0, teeth_y, x1, teeth_y), fill=OUTLINE, width=max(1, int(s * 0.006)))

    # ---- eyes
    for ex, ey, r in ((0.31, 0.52, 0.048), (0.45, 0.50, 0.044)):
        cx, cy, rr = int(s * ex), int(s * ey), int(s * r)
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=WHITE, outline=OUTLINE, width=ow)
        pr = int(rr * 0.42)
        d.ellipse((cx - pr, cy - pr, cx + pr, cy + pr), fill=OUTLINE)

    # ---- cheeks
    for cx, cy in ((0.255, 0.615), (0.545, 0.615)):
        rx, ry = int(s * 0.036), int(s * 0.026)
        x, y = int(s * cx), int(s * cy)
        d.ellipse((x - rx, y - ry, x + rx, y + ry), fill=PINK)

    # ---- small side fin
    d.arc((int(s * 0.52), int(s * 0.74), int(s * 0.70), int(s * 0.90)), start=200, end=330,
          fill=OUTLINE, width=max(1, int(s * 0.008)))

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
