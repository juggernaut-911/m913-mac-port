"""Renders the app icon (AppIcon-1024.png): a frosted glass M913 over the app's
moving colour backdrop. Run: python3 make_icon.py  (needs Pillow and numpy)."""
import math, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 2048                       # draw at 2x, downscale at the end
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "AppIcon-1024.png")

def squircle_mask(size, box, n=5.0):
    x0, y0, x1, y1 = box
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    cx, cy, a, b = (x0 + x1) / 2, (y0 + y1) / 2, (x1 - x0) / 2, (y1 - y0) / 2
    d = np.abs((xx - cx) / a) ** n + np.abs((yy - cy) / b) ** n
    return Image.fromarray((np.clip((1.0 - d) * 60 + 0.5, 0, 1) * 255).astype(np.uint8))

def blob(size, cx, cy, r, rgb, alpha, blur):
    layer = Image.new("RGBA", (size, size), rgb + (0,))
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).ellipse((cx - r, cy - r, cx + r, cy + r), fill=int(255 * alpha))
    layer.putalpha(m.filter(ImageFilter.GaussianBlur(blur)))
    return layer

def mouse_mask(size, cx, cy, w, h):
    """Top-down gaming mouse: narrow nose, wide palm, slight waist."""
    pts = []
    for i in range(720):
        t = 2 * math.pi * i / 720
        c, s = math.cos(t), math.sin(t)
        n = 2.6
        x = math.copysign(abs(c) ** (2 / n), c)
        y = math.copysign(abs(s) ** (2 / n), s)        # y: -1 nose, +1 palm
        width = 0.78 + 0.22 * (y + 1) / 2              # wider towards the palm
        width -= 0.05 * math.exp(-((y - 0.05) / 0.25) ** 2)  # waist for the thumb
        pts.append((cx + x * w / 2 * width, cy + y * h / 2))
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    return m.filter(ImageFilter.GaussianBlur(1.2))

def main():
    ink = (13, 15, 26)
    margin = 200
    card = (margin, margin, S - margin, S - margin)
    icon = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # Backdrop: deep ink with the app's blurred colour fields.
    bg = Image.new("RGBA", (S, S), ink + (255,))
    for b in [
        blob(S, 560, 560, 520, (255, 36, 80), 0.9, 240),     # Redragon red
        blob(S, 1500, 820, 520, (140, 70, 255), 0.75, 260),   # purple
        blob(S, 1050, 1580, 560, (0, 210, 255), 0.55, 280),   # cyan
    ]:
        bg = Image.alpha_composite(bg, b)
    # Soft top light and vignette.
    yy = np.linspace(0, 1, S, dtype=np.float32)[:, None]
    shade = np.clip(0.35 * (yy - 0.35), 0, 1) * np.ones((1, S), np.float32)
    bg = Image.alpha_composite(bg, Image.fromarray(np.dstack([np.zeros((S, S, 3), np.uint8), (shade * 255).astype(np.uint8)]), "RGBA"))

    # Mouse body, tilted for some motion.
    tilt = -14
    cx, cy, mw, mh = S // 2, S // 2 + 30, 720, 1160
    body = mouse_mask(S, cx, cy, mw, mh).rotate(tilt, resample=Image.BICUBIC, center=(cx, cy))

    # Shadow and coloured glow under the mouse.
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    shadow.putalpha(body.transform((S, S), Image.AFFINE, (1, 0, -30, 0, 1, -60)).filter(ImageFilter.GaussianBlur(70)).point(lambda v: int(v * 0.7)))
    bg = Image.alpha_composite(bg, shadow)
    glow = Image.new("RGBA", (S, S), (255, 50, 100, 0))
    glow.putalpha(body.filter(ImageFilter.GaussianBlur(110)).point(lambda v: int(v * 0.55)))
    bg = Image.alpha_composite(bg, glow)

    # Frosted glass: blurred, lifted and slightly desaturated backdrop inside the mouse.
    frost = bg.filter(ImageFilter.GaussianBlur(80))
    frost = Image.blend(frost, Image.new("RGBA", (S, S), (235, 238, 255, 255)), 0.22)
    gx = np.linspace(0, 1, S, dtype=np.float32)[None, :]
    gy = np.linspace(0, 1, S, dtype=np.float32)[:, None]
    sheen = np.clip(0.38 - 1.0 * (gx + gy - 0.62), 0, 0.38)
    frost = Image.alpha_composite(frost, Image.fromarray(np.dstack([np.full((S, S, 3), 255, np.uint8), (sheen * 255).astype(np.uint8)]), "RGBA"))
    under = np.clip((gy - 0.55) * 0.9, 0, 0.35) * np.ones((1, S), np.float32)
    frost = Image.alpha_composite(frost, Image.fromarray(np.dstack([np.zeros((S, S, 3), np.uint8), (under * 255).astype(np.uint8)]), "RGBA"))
    frost.putalpha(body)
    bg = Image.alpha_composite(bg, frost)

    # Details, drawn upright and then tilted with the body.
    deco = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    upright = mouse_mask(S, cx, cy, mw, mh)
    d = ImageDraw.Draw(deco)
    top = cy - mh // 2
    seam_end = top + int(mh * 0.40)
    d.line([(cx, top + 26), (cx, seam_end)], fill=(255, 255, 255, 120), width=7)
    palm = Image.new("L", (S, S), 0)
    ImageDraw.Draw(palm).arc((cx - mw * 0.66, seam_end - 210, cx + mw * 0.66, seam_end + 210), 22, 158, fill=255, width=6)
    palm = ImageChops.multiply(palm, upright).point(lambda v: int(v * 0.4))
    deco = Image.alpha_composite(deco, Image.merge("RGBA", (*[Image.new("L", (S, S), 255)] * 3, palm)))

    # Glowing scroll wheel.
    wy0, wy1 = top + 170, top + 380
    wm = Image.new("L", (S, S), 0)
    ImageDraw.Draw(wm).rounded_rectangle((cx - 44, wy0, cx + 44, wy1), 44, fill=255)
    wg = Image.new("RGBA", (S, S), (255, 70, 120, 0)); wg.putalpha(wm.filter(ImageFilter.GaussianBlur(44)))
    deco = Image.alpha_composite(deco, wg)
    d = ImageDraw.Draw(deco)
    d.rounded_rectangle((cx - 32, wy0, cx + 32, wy1), 32, fill=(255, 84, 132, 255), outline=(255, 215, 228, 255), width=5)
    for k in range(1, 6):
        y = wy0 + k * (wy1 - wy0) / 6
        d.line([(cx - 18, y), (cx + 18, y)], fill=(255, 195, 212, 210), width=4)

    # The M913's twelve side buttons: a 3 x 4 lit grid on a recessed glass panel.
    step, r = 82, 27
    gx0 = cx - mw // 2 + 120
    gy0 = cy + 30
    panel = (gx0 - r - 26, gy0 - r - 26, gx0 + 2 * step + r + 26, gy0 + 3 * step + r + 26)
    d.rounded_rectangle(panel, 46, fill=(10, 12, 24, 120), outline=(255, 255, 255, 70), width=4)
    keys = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    kd = ImageDraw.Draw(keys)
    colours = [(255, 64, 118), (178, 92, 255), (40, 205, 255)]
    for row in range(4):
        for col in range(3):
            x, y, c = gx0 + col * step, gy0 + row * step, colours[col]
            kd.rounded_rectangle((x - r, y - r, x + r, y + r), 12, fill=c + (240,), outline=(255, 255, 255, 180), width=3)
    deco = Image.alpha_composite(deco, keys.filter(ImageFilter.GaussianBlur(24)))
    deco = Image.alpha_composite(deco, keys)

    # Rim light.
    edge = ImageChops.subtract(upright, upright.filter(ImageFilter.MinFilter(9)))
    rim = Image.new("RGBA", (S, S), (255, 255, 255, 0)); rim.putalpha(edge.point(lambda v: int(v * 0.85)))
    deco = Image.alpha_composite(deco, rim)
    bg = Image.alpha_composite(bg, deco.rotate(tilt, resample=Image.BICUBIC, center=(cx, cy)))

    # Clip to the macOS squircle with a thin glass border and drop shadow.
    mask = squircle_mask(S, card)
    tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    tile.paste(bg, (0, 0), mask)
    border = ImageChops.subtract(mask, mask.filter(ImageFilter.MinFilter(7)))
    bl = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    bl.putalpha(border.point(lambda v: int(v * 0.35)))
    tile = Image.alpha_composite(tile, bl)
    drop = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    drop.putalpha(mask.transform((S, S), Image.AFFINE, (1, 0, 0, 0, 1, -20)).filter(ImageFilter.GaussianBlur(36)).point(lambda v: int(v * 0.35)))
    icon = Image.alpha_composite(icon, drop)
    icon = Image.alpha_composite(icon, tile)
    icon.resize((1024, 1024), Image.LANCZOS).save(OUT)
    print("wrote", OUT)

if __name__ == "__main__":
    main()
