"""build_opencode_vps_icon.py - draw the OpenCode mark + Finnish flag badge.

Outputs:
  assets/opencode-vps.png  (512 preview)
  assets/opencode-vps.ico  (16,24,32,48,64,128,256)
ASCII source, no external assets required.
"""

import os

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")

S = 512
BLACK = (10, 10, 12, 255)
WHITE = (255, 255, 255, 255)
INNER = (36, 36, 36, 255)
FIN_BLUE = (0, 47, 108, 255)
BADGE_EDGE = (208, 208, 208, 255)


def base_mark(size):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    m = int(size * 0.04)
    d.rounded_rectangle((m, m, size - m, size - m), radius=int(size * 0.19), fill=BLACK)
    # white frame (source proportions ~ x 0.39-0.81, y 0.17-0.78)
    d.rectangle((int(size * 0.39), int(size * 0.17), int(size * 0.81), int(size * 0.78)), fill=WHITE)
    # inner dark window
    d.rectangle((int(size * 0.48), int(size * 0.28), int(size * 0.69), int(size * 0.61)), fill=INNER)
    return img


def badge(size):
    """Finnish flag plate with soft shadow, returned as an RGBA layer."""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    x0, y0 = int(size * 0.545), int(size * 0.665)
    x1, y1 = int(size * 0.955), int(size * 0.955)

    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        (x0 + 3, y0 + 5, x1 + 3, y1 + 5), radius=int(size * 0.045), fill=(0, 0, 0, 130)
    )
    layer = Image.alpha_composite(layer, shadow.filter(ImageFilter.GaussianBlur(size * 0.012)))

    d = ImageDraw.Draw(layer)
    d.rounded_rectangle((x0, y0, x1, y1), radius=int(size * 0.045), fill=WHITE, outline=BADGE_EDGE,
                        width=max(1, int(size * 0.008)))

    pad = int(size * 0.022)
    fx0, fy0, fx1, fy1 = x0 + pad, y0 + pad, x1 - pad, y1 - pad
    fw, fh = fx1 - fx0, fy1 - fy0
    flag = Image.new("RGBA", (fw, fh), WHITE)
    fd = ImageDraw.Draw(flag)
    band_w = int(fw * 0.22)
    band_h = int(fh * 0.30)
    cx = int(fw * 0.38)
    cy = int(fh * 0.50)
    fd.rectangle((cx - band_w // 2, 0, cx - band_w // 2 + band_w, fh), fill=FIN_BLUE)
    fd.rectangle((0, cy - band_h // 2, fw, cy - band_h // 2 + band_h), fill=FIN_BLUE)

    mask = Image.new("L", (fw, fh), 0)
    ImageDraw.Draw(mask).rectangle((0, 0, fw, fh), fill=255)
    layer.paste(flag, (fx0, fy0), mask)
    return layer


def build(size):
    img = base_mark(size)
    return Image.alpha_composite(img, badge(size))


def main():
    os.makedirs(ASSETS, exist_ok=True)
    big = build(1024)
    png = os.path.join(ASSETS, "opencode-vps.png")
    big.resize((S, S), Image.LANCZOS).save(png)

    sizes = [16, 24, 32, 48, 64, 128, 256]
    frames = [build(s * 4).resize((s, s), Image.LANCZOS) for s in sizes]
    ico = os.path.join(ASSETS, "opencode-vps.ico")
    frames[-1].save(ico, format="ICO", sizes=[(s, s) for s in sizes])
    print("png:", png)
    print("ico:", ico, os.path.getsize(ico), "bytes")


if __name__ == "__main__":
    main()
