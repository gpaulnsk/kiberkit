#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""build_kit_logo.py - project logo drawn after the cartoon whale reference.

Reference: violet whale tilted slightly, blue spiky fountain crest on the head,
two big round eyes close together, pink cheek, wide grin on the left half with
a row of big square teeth hanging from the top edge, small two-lobed tail on
the right, short pectoral-fin stroke, thick dark outline. Background is a
plain warm tile.

Outputs: assets/kit-logo.png (512), kit-logo-64.png, kit-logo.ico.
ASCII source.
"""

from __future__ import annotations

import math
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")

BODY = (139, 124, 208, 255)       # violet body
BODY_SHADE = (120, 105, 190, 255)
CREST = (169, 203, 238, 255)      # light blue fountain crest
CREST_DARK = (106, 147, 196, 255)
OUTLINE = (46, 37, 69, 255)       # thick dark outline
WHITE = (255, 255, 255, 255)
PINK = (242, 174, 196, 255)
TILE = (247, 236, 208, 255)       # warm paper tile
TILE_EDGE = (228, 214, 182, 255)

TILT = -8.0                       # whale tilt, degrees


def _rot(px: float, py: float, cx: float, cy: float) -> tuple[float, float]:
    a = math.radians(TILT)
    dx, dy = px - cx, py - cy
    return (cx + dx * math.cos(a) - dy * math.sin(a),
            cy + dx * math.sin(a) + dy * math.cos(a))


def draw_whale(s: int) -> Image.Image:
    """Whale on a transparent layer, already tilted."""
    layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    ow = max(3, int(s * 0.013))
    cx, cy = s * 0.44, s * 0.55

    # ---- crest (behind the head): spiky fountain plume
    ccx, ccy = s * 0.410, s * 0.405
    spikes = [(-0.092, 0.020, -0.074, -0.100),
              (-0.054, 0.006, -0.032, -0.128),
              (-0.014, -0.006, 0.000, -0.142),
              (0.026, -0.002, 0.024, -0.130),
              (0.064, 0.008, 0.056, -0.106),
              (0.096, 0.020, 0.086, -0.070)]
    for x1, y1, x2, y2 in spikes:
        mx = (x1 + x2) / 2
        my = (y1 + y2) / 2
        d.polygon([(ccx + x1 * s, ccy + y1 * s),
                   (ccx + mx * s + s * 0.013, ccy + my * s),
                   (ccx + x2 * s, ccy + y2 * s),
                   (ccx + mx * s - s * 0.013, ccy + my * s)],
                  fill=CREST, outline=CREST_DARK)
    d.arc((ccx - s * 0.105, ccy - s * 0.050, ccx + s * 0.105, ccy + s * 0.050),
          start=190, end=350, fill=CREST_DARK, width=max(2, int(s * 0.009)))

    # ---- tail: two rounded lobes on the right
    def lobe(cx_, cy_, rx_, ry_, a_from, a_to, step=-5.0):
        pts = []
        a = a_from
        while True:
            pts.append((s * (cx_ + rx_ * math.cos(math.radians(a))),
                        s * (cy_ - ry_ * math.sin(math.radians(a)))))
            if abs(a - a_to) < 1e-6:
                break
            a += step if (a_to - a_from) * step > 0 else -step
        return pts

    tail_pts = (lobe(0.762, 0.492, 0.072, 0.052, 185, -5)
                + [(s * 0.735, s * 0.548)]
                + lobe(0.762, 0.598, 0.072, 0.052, -5, -175)
                + [(s * 0.655, s * 0.545)])
    d.polygon(tail_pts, fill=BODY)
    d.line(tail_pts + [tail_pts[0]], fill=OUTLINE, width=ow, joint="curve")

    # ---- body: wide oval
    d.ellipse((s * 0.145, s * 0.375, s * 0.735, s * 0.830),
              fill=BODY, outline=OUTLINE, width=ow)

    # ---- pectoral fin stroke
    d.arc((s * 0.520, s * 0.660, s * 0.640, s * 0.760), start=300, end=95,
          fill=OUTLINE, width=max(2, int(s * 0.008)))

    # ---- eyes: two big round eyes close together
    for ex, ey, r, px_, py_ in ((0.330, 0.470, 0.060, 0.012, 0.010),
                                 (0.450, 0.452, 0.054, 0.010, 0.010)):
        cxx, cyy, rr = s * ex, s * ey, s * r
        d.ellipse((cxx - rr, cyy - rr, cxx + rr, cyy + rr),
                  fill=WHITE, outline=OUTLINE, width=ow)
        pr = rr * 0.36
        d.ellipse((cxx - pr + s * px_, cyy - pr + s * py_,
                   cxx + pr + s * px_, cyy + pr + s * py_), fill=OUTLINE)

    # ---- pink cheek
    rx, ry = s * 0.030, s * 0.025
    x, y = s * 0.556, s * 0.520
    d.ellipse((x - rx, y - ry, x + rx, y + ry), fill=PINK)

    # ---- grin: wide smile on the left, big teeth hanging from the top edge
    gx0, gy0, gx1 = s * 0.175, s * 0.585, s * 0.615
    depth = s * 0.205
    bottom = []
    steps = 72
    for i in range(steps + 1):
        t = i / steps
        x = gx1 + (gx0 - gx1) * t
        y = gy0 + depth * (math.sin(math.pi * t) ** 0.7)
        bottom.append((x, y))
    mouth = [(gx0, gy0), (gx1, gy0)] + bottom
    d.polygon(mouth, fill=WHITE)
    d.line(mouth + [mouth[0]], fill=OUTLINE, width=ow, joint="curve")
    n_teeth = 6
    for i in range(1, n_teeth):
        x = gx0 + (gx1 - gx0) * i / n_teeth
        d.line((x, gy0, x, gy0 + depth * 0.42), fill=OUTLINE,
               width=max(2, int(s * 0.007)))

    return layer


def draw_logo(size: int = 1024) -> Image.Image:
    s = size
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # paper tile
    m = int(s * 0.02)
    d.rounded_rectangle((m, m, s - m, s - m), radius=int(s * 0.11),
                        fill=TILE, outline=TILE_EDGE, width=max(1, int(s * 0.004)))

    whale = draw_whale(s)
    whale = whale.rotate(TILT, resample=Image.BICUBIC, center=(s * 0.44, s * 0.55))
    img.alpha_composite(whale)
    return img


def main() -> None:
    os.makedirs(ASSETS, exist_ok=True)
    big = draw_logo(1024)
    big.resize((512, 512), Image.LANCZOS).save(os.path.join(ASSETS, "kit-logo.png"))
    big.resize((64, 64), Image.LANCZOS).save(os.path.join(ASSETS, "kit-logo-64.png"))
    sizes = [16, 32, 48, 64, 128, 256]
    frames = [big.resize((n, n), Image.LANCZOS) for n in sizes]
    frames[-1].save(os.path.join(ASSETS, "kit-logo.ico"), format="ICO",
                    sizes=[(n, n) for n in sizes])
    print("logo rebuilt: assets/kit-logo.png, kit-logo-64.png, kit-logo.ico")


if __name__ == "__main__":
    main()
