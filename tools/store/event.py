#!/usr/bin/env python3
"""Renders the two images of the App Store In-App Event: a cosy snowy town at night (no text, logo or phone).

usage: python3 tools/store/event.py --sprites <snow sprites dir (L0..L4)> --out <dir>
writes event-card.png (1920x1080) and event-details.png (1080x1920), RGB without alpha.
Deterministic (seeded). Projection, glow and clipping come from panorama.py; ids and anchors from the app's catalog.
The subject sits in the middle (upper middle in the vertical image: the App Store puts text over the bottom third).
No signed buildings (no text) and no x-* sprites (no Christmas decorations).
"""
import argparse
import json
import os
import random

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

import panorama as pano

CATALOG = os.path.join(pano.ROOT, "assets", "sprites", "catalog.json")
CAT = {e["id"]: e for e in json.load(open(CATALOG))}
NIGHT = (0.56, 0.66, 0.94)           # multiply colour of everything that does not shine
WARM = (255, 178, 84)
LAMPS = {"l2-road-lit-ns": [(0.22, 0.315), (0.587, 0.318)], "l2-road-lit-we": [(0.403, 0.19), (0.403, 0.454)]}   # lamp heads


def sprite(root, sid, k):
    """(night-tinted sprite with lit windows, mask of the lit windows), scaled by k."""
    a = np.asarray(Image.open(os.path.join(root, CAT[sid]["file"])).convert("RGBA")).astype(np.float32)
    r, g, b, alpha = (a[..., i] for i in range(4))
    lit = (b - r > 55) & (b - g > 18) & (r < 165) & (b > 120) & (alpha > 200)     # window glass
    if CAT[sid]["kind"] != "building":
        lit &= False
    out = a.copy()
    for i in range(3):
        out[..., i] *= NIGHT[i]
    lum = np.clip((0.3 * r + 0.6 * g + 0.1 * b) / 135.0, 0.75, 1.15)
    glass = (232, 172, 92) if CAT[sid]["level"] == 4 else (255, 205, 112)     # a tower of glass must not glare
    for i, c in enumerate(glass):
        out[..., i] = np.where(lit, np.clip(c * lum, 0, 255), out[..., i])
    img = Image.fromarray(out.astype(np.uint8), "RGBA")
    size = (max(1, round(img.width * k)), max(1, round(img.height * k)))
    img = img.convert("RGBa").resize(size, Image.Resampling.LANCZOS).convert("RGBA")
    mask = Image.fromarray((lit * (150 if CAT[sid]["level"] == 4 else 255)).astype(np.uint8), "L").resize(size, Image.Resampling.LANCZOS)
    return img, mask


def soft_ellipse(img, cx, cy, rx, ry, color, strength):
    g = pano.glow(int(rx * 2), color, strength).resize((int(rx * 2), max(2, int(ry * 2))), Image.Resampling.BILINEAR)
    pano.paste_clip(img, g, int(cx - rx), int(cy - ry))


def sky(w, h):
    f = np.linspace(0, 1, h)
    stops = [0.0, 0.45, 0.75, 1.0]
    cols = [(9, 13, 42), (25, 36, 92), (48, 58, 124), (20, 28, 72)]
    col = np.stack([np.interp(f, stops, [c[i] for c in cols]) for i in range(3)], -1)
    return Image.fromarray(np.broadcast_to(col[:, None, :], (h, w, 3)).astype(np.uint8), "RGB").convert("RGBA")


def stars(img, rnd, n):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for _ in range(n):
        x, y = rnd.random() * img.width, rnd.random() ** 1.4 * img.height * 0.66
        s = rnd.choice([0.8, 1, 1, 1.4, 1.8])
        d.ellipse((x - s, y - s, x + s, y + s), fill=(255, 246, 222, rnd.randint(70, 220)))
    img.alpha_composite(layer.filter(ImageFilter.GaussianBlur(2.5)))
    img.alpha_composite(layer)


def moon(img, cx, cy, r):
    for size, color, a in ((r * 11, (140, 165, 255), 0.55), (r * 5, (230, 232, 255), 0.55)):
        pano.paste_clip(img, pano.glow(int(size), color, a), int(cx - size // 2), int(cy - size // 2))
    S = 4
    m = Image.new("RGBA", (2 * r * S, 2 * r * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(m)
    d.ellipse((0, 0, 2 * r * S - 1, 2 * r * S - 1), fill=(250, 241, 210, 255))
    for px, py, pr in [(-0.35, -0.25, 0.22), (0.30, 0.15, 0.28), (-0.10, 0.48, 0.15), (0.42, -0.42, 0.11)]:
        x, y, rr = r * S * (1 + px), r * S * (1 + py), r * S * pr
        d.ellipse((x - rr, y - rr, x + rr, y + rr), fill=(233, 223, 196, 255))
    m = m.resize((2 * r, 2 * r), Image.Resampling.LANCZOS)
    img.alpha_composite(m, (cx - r, cy - r))


def hills(img, rnd, base, amp):
    """Two dim snowy ridges with a few dark pines, behind the island."""
    w, h = img.size
    x = np.arange(w)
    for lift, col, phase in ((amp, (50, 66, 130), 0.4), (0, (38, 52, 110), 2.3)):
        y = base - lift + amp * (0.6 * np.sin(x / 300.0 + phase) + 0.3 * np.sin(x / 117.0 + phase * 2))
        layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        d.polygon([(0, h)] + [(int(i), float(y[i])) for i in range(0, w, 4)] + [(w, float(y[-1])), (w, h)],
                  fill=col + (255,))
        for _ in range(w // 60):
            px = rnd.randrange(w)
            py, s = y[px] + rnd.uniform(4, 40), rnd.uniform(14, 30)
            d.polygon([(px, py - s * 1.5), (px - s * 0.55, py), (px + s * 0.55, py)], fill=(27, 40, 90, 255))
        fade = np.clip(1 - (np.arange(h) - base) / (h - base + 1) * 0.75, 0.25, 1)
        a = np.asarray(layer.getchannel("A")).astype(np.float32) * fade[:, None]
        layer.putalpha(Image.fromarray(a.astype(np.uint8), "L"))
        img.alpha_composite(layer)


def island_base(img, pts, depth):
    """Side faces under the diamond: a lip of snow, then soil."""
    S = 3
    layer = Image.new("RGBA", (img.width * S, img.height * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    left, bottom, right = pts
    for a, b, snow, soil in ((left, bottom, (150, 172, 232), (74, 55, 82)), (bottom, right, (117, 139, 206), (55, 41, 68))):
        for y0, y1, col in ((0, depth, soil), (0, depth * 0.3, snow)):
            d.polygon([(a[0] * S, (a[1] + y0) * S), (b[0] * S, (b[1] + y0) * S),
                       (b[0] * S, (b[1] + y1) * S), (a[0] * S, (a[1] + y1) * S)], fill=col + (255,))
    img.alpha_composite(layer.resize(img.size, Image.Resampling.LANCZOS))


def screen(img, mask, gain, color):
    mask = mask.point(lambda v: min(255, int(v * gain)))
    glow = Image.merge("RGB", [mask.point(lambda v, c=c: v * c // 255) for c in color])
    img.paste(ImageChops.screen(img.convert("RGB"), glow).convert("RGBA"))


def town(img, root, n, k, cx, top, pieces):
    """n x n island with a crossroad; `pieces` = {(c, r): sprite id} (origin cell of the footprint)."""
    hw, hh = pano.HW * k, pano.HH * k
    mid = n // 2

    def centre(c, r):
        return cx + (c - r) * hw, top + (c + r) * hh

    left, bottom, right = (cx - n * hw, top + (n - 1) * hh), (cx, top + (2 * n - 1) * hh), (cx + n * hw, top + (n - 1) * hh)
    soft_ellipse(img, cx, top + (n - 1) * hh, n * hw * 1.35, n * hh * 1.9, (132, 158, 255), 0.45)
    island_base(img, (left, bottom, right), 70 * k)

    def paste(sid, c, r, lights=None, bulbs=None):
        sp, mask = sprite(root, sid, k)
        fw, fd = CAT[sid]["footprint"]
        px, py = centre(c + (fw - 1) / 2, r + (fd - 1) / 2)
        x0 = round(px - CAT[sid]["anchor"][0] * sp.width)
        y0 = round(py - (1 - CAT[sid]["anchor"][1]) * sp.height)
        pano.paste_clip(img, sp, x0, y0)
        if lights is not None:                 # what stands in front hides the light behind it
            black = Image.new("L", sp.size, 0)
            lights.paste(black, (x0, y0), sp.getchannel("A"))
            lights.paste(mask, (x0, y0), mask)
            bulbs.paste(black, (x0, y0), sp.getchannel("A"))
            for u, v in LAMPS.get(sid, []):
                x, y = x0 + u * sp.width, y0 + v * sp.height
                ImageDraw.Draw(bulbs).ellipse((x - 7 * k, y - 4 * k, x + 7 * k, y + 6 * k), fill=255)
        return x0, y0, sp

    ground = []
    for c, r in sorted(((c, r) for c in range(n) for r in range(n)), key=lambda p: (p[0] + p[1], p[0])):
        if c == mid and r == mid:
            sid = "t-road-crossroad-nesw"
        elif r == mid:
            sid = "l2-road-lit-we" if c in (1, n - 2) else "t-road-straight-ew"
        elif c == mid:
            sid = "l2-road-lit-ns" if r in (1, n - 2) else "t-road-straight-ns"
        else:
            sid = "t-grass-a" if (c + r) % 2 == 0 else "t-grass-b"
        if sid in LAMPS:
            ground.append((sid, c, r))
            sid = "t-road-straight-ns" if c == mid else "t-road-straight-ew"
        paste(sid, c, r)
    for (c, r), sid in pieces.items():         # warm light spilling on the snow
        if CAT[sid]["kind"] == "building":
            fw, fd = CAT[sid]["footprint"]
            px, py = centre(c + (fw - 1) / 2, r + (fd - 1) / 2)
            soft_ellipse(img, px, py + hh * 0.35 * fw, hw * 1.15 * fw, hh * 1.15 * fd, WARM, 0.55)
    items = [(c + r, c, r, sid) for sid, c, r in ground]
    for (c, r), sid in pieces.items():
        fw, fd = CAT[sid]["footprint"]
        items.append((c + r + fw + fd - 2, c, r, sid))
    lights = Image.new("L", img.size, 0)
    bulbs = Image.new("L", img.size, 0)
    for _, c, r, sid in sorted(items):
        paste(sid, c, r, lights, bulbs)
        if sid in LAMPS:                   # a pool of lamp light; buildings in front are drawn after it
            soft_ellipse(img, *centre(c, r), hw * 1.25, hh * 1.25, WARM, 0.75)
    screen(img, lights.filter(ImageFilter.GaussianBlur(12 * k)), 2.6, WARM)        # window glow
    screen(img, bulbs.filter(ImageFilter.GaussianBlur(17 * k)), 11.0, WARM)         # lamp halo
    screen(img, bulbs.filter(ImageFilter.GaussianBlur(1)), 1.0, (255, 226, 160))   # the bulb itself


def snowfall(img, rnd, counts):
    for n, lo, hi, alpha, blur in zip(counts, (1.0, 2.2, 5.0), (2.0, 3.8, 9.0), (150, 215, 170), (0.4, 0.8, 3.0)):
        layer = Image.new("RGBA", img.size, (235, 242, 255, 0))
        d = ImageDraw.Draw(layer)
        for _ in range(n):
            x, y, s = rnd.random() * img.width, rnd.random() * img.height, rnd.uniform(lo, hi)
            d.ellipse((x - s, y - s, x + s, y + s), fill=(235, 242, 255, rnd.randint(alpha // 2, alpha)))
        img.alpha_composite(layer.filter(ImageFilter.GaussianBlur(blur)))


def card(root):
    rnd = random.Random(7)
    img = sky(1920, 1080)
    stars(img, rnd, 420)
    moon(img, 1610, 200, 86)
    hills(img, rnd, 800, 62)
    pieces = {
        # back quadrant (top of the diamond): tall ones
        (0, 0): "l1-bigblock-e", (2, 0): "d-pines", (0, 2): "d-pines", (2, 1): "l1-house-r-0", (1, 2): "l1-house-t-0",
        (2, 2): "l1-house-a-0",
        # right quadrant
        (4, 0): "l1-bigblock-j", (6, 0): "d-pines", (6, 1): "l1-house-m-0", (4, 2): "l1-house-e-0",
        (5, 2): "d-bench-lamp", (6, 2): "l1-house-k-0",
        # left quadrant
        (0, 4): "l2-park-fountain", (2, 4): "l1-house-m-0", (2, 5): "d-clock-tower", (0, 6): "l1-house-e-0",
        (1, 6): "d-pines", (2, 6): "l1-house-a-0",
        # front quadrant: low houses, so nothing hides the crossroad
        (4, 4): "l1-house-k-0", (5, 4): "l1-house-a-0", (6, 4): "d-pines", (4, 5): "d-gazebo",
        (6, 5): "l1-house-t-0", (4, 6): "l1-house-r-0", (5, 6): "d-campfire", (6, 6): "l1-house-m-0",
        (5, 5): "l1-house-e-0",
    }
    town(img, root, 7, 0.80, 960, 280, pieces)
    snowfall(img, rnd, (900, 260, 36))
    return img.convert("RGB")


def details(root):
    rnd = random.Random(12)
    img = sky(1080, 1920)
    stars(img, rnd, 420)
    moon(img, 810, 270, 92)
    hills(img, rnd, 1220, 70)
    pieces = {
        (0, 0): "l4-sky-a-0",
        (3, 0): "l1-house-r-0", (4, 0): "d-pines", (3, 1): "l1-house-a-0", (4, 1): "l1-house-t-0",
        (0, 3): "l1-house-m-0", (1, 3): "d-clock-tower", (0, 4): "d-pines", (1, 4): "l1-house-e-0",
        (3, 3): "l1-house-k-0", (4, 3): "d-pines", (3, 4): "d-campfire", (4, 4): "l1-house-a-0",
    }
    town(img, root, 5, 0.80, 540, 700, pieces)
    snowfall(img, rnd, (1000, 280, 42))
    return img.convert("RGB")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sprites", required=True, help="folder with the snowy sprites (L0 .. L4)")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    for name, fn in (("event-card.png", card), ("event-details.png", details)):
        path = os.path.join(a.out, name)
        im = fn(a.sprites)
        im.save(path, optimize=True)
        print(path, im.size, im.mode)


if __name__ == "__main__":
    main()
