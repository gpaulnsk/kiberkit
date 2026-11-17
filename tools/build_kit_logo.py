#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""build_kit_logo.py - draw the kiberkit logo: a smiling purple whale with a spout.

Outputs:
  assets/kit-logo.png      512x512 tile (dark rounded square)
  assets/kit-logo-64.png   favicon
  assets/kit-logo.ico      multi-size icon (for shortcuts, later)

Palette: violet #6C4DF6, lavender #B9A8FF, pale #EDE9FF, ink #151B2B.
ASCII source.
"""

from __future__ import annotations

import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")

VIOLET = (108, 77, 246, 255)
VIOLET_LIGHT = (139, 108, 255, 255)
LAVENDER = (185, 168, 255, 255)
PALE = (237, 233, 255, 255)
INK = (21, 27, 43, 255)
TILE = (21, 27, 43, 255)
TILE_EDGE = (42, 51, 80, 255)
BLUSH = (255, 168, 205, 255)


def draw_logo(size: int = 1024) -> Image.Image:
    s = size
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # tile
    m = int(s * 0.03)
    d.rounded_rectangle((m, m, s - m, s - m), radius=int(s * 0.21), fill=TILE, outline=TILE_EDGE,
                        width=max(1, int(s * 0.006)))

    # fountain (behind the head): two arcs + droplets
    fx = int(s * 0.50)
    fy = int(s * 0.36)
    w = max(2, int(s * 0.014))
    for i, (dx, dy, r) in enumerate(((0.0, -0.10, 0.017), (-0.055, -0.055, 0.013),
                                     (0.055, -0.055, 0.013), (-0.085, -0.005, 0.010),
                                     (0.085, -0.005, 0.010))):
        cx = int(fx + dx * s)
        cy = int(fy + dy * s)
        rr = int(r * s)
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=LAVENDER)

    # spout base arcs
    d.arc((fx - int(s * 0.10), fy + int(s * 0.03), fx + int(s * 0.10), fy + int(s * 0.10)),
          start=200, end=340, fill=LAVENDER, width=w)

    # tail (right side)
    tx, ty = int(s * 0.78), int(s * 0.63)
    d.polygon([(tx - int(s * 0.02), ty - int(s * 0.06)),
               (tx + int(s * 0.10), ty - int(s * 0.10)),
               (tx + int(s * 0.075), ty),
               (tx + int(s * 0.10), ty + int(s * 0.10)),
               (tx - int(s * 0.02), ty + int(s * 0.06))], fill=VIOLET)

    # body
    bx0, by0 = int(s * 0.16), int(s * 0.42)
    bx1, by1 = int(s * 0.80), int(s * 0.80)
    d.ellipse((bx0, by0, bx1, by1), fill=VIOLET)

    # belly
    d.ellipse((int(s * 0.26), int(s * 0.60), int(s * 0.70), int(s * 0.78)), fill=PALE)

    # highlight on the body
    d.ellipse((int(s * 0.22), int(s * 0.47), int(s * 0.50), int(s * 0.58)), fill=VIOLET_LIGHT)

    # eye
    ex, ey = int(s * 0.38), int(s * 0.575)
    r = int(s * 0.034)
    d.ellipse((ex - r, ey - r, ex + r, ey + r), fill=PALE)
    r2 = int(s * 0.017)
    d.ellipse((ex - r2, ey - r2, ex + r2, ey + r2), fill=INK)
    # sparkle in the eye
    r3 = max(1, int(s * 0.006))
    d.ellipse((ex - r2, ey - r2, ex - r2 + 2 * r3, ey - r2 + 2 * r3), fill=PALE)

    # smile
    d.arc((int(s * 0.31), int(s * 0.615), int(s * 0.53), int(s * 0.745)), start=15, end=150,
          fill=INK, width=max(2, int(s * 0.018)))

    # blush
    d.ellipse((int(s * 0.44), int(s * 0.665), int(s * 0.50), int(s * 0.705)), fill=BLUSH)

    return img


def main() -> None:
    os.makedirs(ASSETS, exist_ok=True)
    big = draw_logo(1024)
    png = os.path.join(ASSETS, "kit-logo.png")
    big.resize((512, 512), Image.LANCZOS).save(png)

    fav = os.path.join(ASSETS, "kit-logo-64.png")
    big.resize((64, 64), Image.LANCZOS).save(fav)

    ico = os.path.join(ASSETS, "kit-logo.ico")
    sizes = [16, 32, 48, 64, 128, 256]
    frames = [big.resize((n, n), Image.LANCZOS) for n in sizes]
    frames[-1].save(ico, format="ICO", sizes=[(n, n) for n in sizes])

    print("png:", png)
    print("favicon:", fav)
    print("ico:", ico)


if __name__ == "__main__":
    main()
