#!/usr/bin/env python3
"""Review images of the snowy sprite set (build 15, step 15b) – for a human to look at, never shipped.

usage: python3 tools/render/snow_review.py [--snow assets/sprites-snow] [--c-sample <dir>] [--out build/snow/review]

Writes into --out:
  sheet-L0.png … sheet-L4.png   every snowy twin of a level at half size on #6f8196, with its id
  pairs-trees / -roofs / -roads / -facades / -sites.png   summer | C sample | new, full size, 6 – 10 sprites each
  roads-network.png             all 19 road tiles joined into one network (snowy grass between them)
  demo_town.png                 tools/render/demo_town.py on the snowy set
and next to --out: ground_colour.txt – the flat lit snow colour of t-grass-a as #rrggbb (the app's snowy ground)
The C sample (the owner's pick, git-ignored) is looked up in build/snow-samples/C-malovany/out of this checkout or of
the main checkout; without it the middle column stays empty. Needs Pillow.
"""
import argparse
import json
import os
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

SPR = "assets/sprites"
BG = (0x6F, 0x81, 0x96, 255)
HALF_W = 0.70710678 * 181.0
HALF_H = 0.35355339 * 181.0

PAIRS = {
    "trees": ["d-pines", "l2-park-fountain", "l2-park-garden", "l2-park-pond", "l2-park-small", "l1-bigblock-e",
              "l3-school"],
    "roofs": ["l1-house-a-0", "l1-house-f-a", "l1-house-k-b", "l1-block-b-0", "l3-firestation", "d-gazebo",
              "d-clock-tower", "d-well", "l2-library-a"],
    "roads": ["t-road-straight-ew", "t-road-straight-ns", "t-road-bend-sw", "t-road-crossing-ew", "t-road-end-e",
              "t-road-intersection-esw", "t-road-crossroad-nesw", "l2-road-lit-ns"],
    "facades": ["l4-sky-a-0", "l4-sky-c-a", "l4-tower-m", "l3-hospital", "l3-police", "l4-sky-d-0"],
    "sites": ["o-site-1", "o-site-2", "o-site-4", "o-ruin-1", "o-ruin-2x4", "o-ruin-flowers-1", "o-scaffold-2",
              "o-crane-00"],
}

# the road network: (column = x / east, row = z / south) -> road id; every one of the 19 road tiles at least once
NETWORK = {
    (0, 0): "t-road-bend-es", (1, 0): "t-road-straight-ew", (2, 0): "t-road-intersection-esw",
    (3, 0): "l2-road-lit-we", (4, 0): "t-road-bend-sw", (6, 0): "t-road-end-s",
    (0, 1): "t-road-straight-ns", (2, 1): "t-road-crossing-ns", (4, 1): "l2-road-lit-ns",
    (5, 1): "t-road-end-e", (6, 1): "t-road-bend-nw",
    (0, 2): "t-road-intersection-nes", (1, 2): "t-road-crossing-ew", (2, 2): "t-road-crossroad-nesw",
    (3, 2): "t-road-straight-ew", (4, 2): "t-road-intersection-nsw",
    (0, 3): "t-road-straight-ns", (2, 3): "t-road-straight-ns", (4, 3): "t-road-end-n",
    (0, 4): "t-road-bend-ne", (1, 4): "t-road-straight-ew", (2, 4): "t-road-intersection-new", (3, 4): "t-road-end-w",
}


def font(size):
    for p in ("/System/Library/Fonts/Supplemental/Arial.ttf", "/Library/Fonts/Arial.ttf"):
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def c_sample_dir(arg):
    if arg:
        return arg
    here = "build/snow-samples/C-malovany/out"
    if os.path.isdir(here):
        return here
    try:
        common = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
                                capture_output=True, text=True, check=True).stdout.strip()
        main = os.path.join(os.path.dirname(common), here)
        return main if os.path.isdir(main) else None
    except (OSError, subprocess.CalledProcessError):
        return None


def sheets(cat, snow, out):
    f = font(12)
    for lvl in sorted({e["level"] for e in cat}):
        files = [(e["id"] + ("" if k == "file" else "." + k[-2:].lower()), e[k]) for e in cat if e["level"] == lvl
                 for k in ("file", "fileEN", "fileCS") if e.get(k)]
        ims = [(i, Image.open(os.path.join(snow, p)).convert("RGBA")) for i, p in files]
        ims = [(i, im.resize((max(1, im.width // 2), max(1, im.height // 2)), Image.Resampling.LANCZOS))
               for i, im in ims]
        rows, row, wsum = [], [], 0                     # shelf packing, rows up to 2400 px wide
        for i, im in ims:
            cw = max(im.width, 7 * len(i)) + 12
            if row and wsum + cw > 2400:
                rows.append(row)
                row, wsum = [], 0
            row.append((i, im, cw))
            wsum += cw
        rows.append(row)
        width = max(sum(cw for _, _, cw in r) for r in rows)
        hts = [max(im.height for _, im, _ in r) + 24 for r in rows]
        sheet = Image.new("RGBA", (width, sum(hts)), BG)
        d = ImageDraw.Draw(sheet)
        y0 = 0
        for r, rh in zip(rows, hts):
            x0 = 0
            for i, im, cw in r:
                sheet.alpha_composite(im, (x0 + (cw - im.width) // 2, y0 + rh - 20 - im.height))
                d.text((x0 + 4, y0 + rh - 17), i, fill=(255, 255, 255), font=f)
                x0 += cw
            y0 += rh
        sheet.convert("RGB").save(os.path.join(out, f"sheet-L{lvl}.png"), optimize=True)


def pairs(cat, snow, csamp, out):
    by = {e["id"]: e for e in cat}
    f = font(14)
    for name, ids in PAIRS.items():
        rows = []
        for i in ids:
            e = by[i]
            ims = [Image.open(os.path.join(SPR, e["file"])).convert("RGBA")]
            cp = os.path.join(csamp, e["file"]) if csamp else None
            ims.append(Image.open(cp).convert("RGBA") if cp and os.path.exists(cp) else None)
            ims.append(Image.open(os.path.join(snow, e["file"])).convert("RGBA"))
            rows.append((i, ims))
        w = max(im.width for _, ims in rows for im in ims if im) + 10
        hts = [max(im.height for im in ims if im) + 22 for _, ims in rows]
        sheet = Image.new("RGBA", (3 * w, sum(hts) + 24), BG)
        d = ImageDraw.Draw(sheet)
        for k, t in enumerate(("summer (shipped)", "C sample", "new (15b)")):
            d.text((k * w + 6, 4), t, fill=(255, 255, 255), font=font(16))
        y = 24
        for (i, ims), h in zip(rows, hts):
            d.text((6, y + 2), i, fill=(255, 255, 255), font=f)
            for k, im in enumerate(ims):
                if im:
                    sheet.alpha_composite(im, (k * w + (w - im.width) // 2, y + 20))
            y += h
        sheet.convert("RGB").save(os.path.join(out, f"pairs-{name}.png"), optimize=True)


def network(cat, snow, out):
    by = {e["id"]: e for e in cat}
    dirs = {"N": (0, -1), "E": (1, 0), "S": (0, 1), "W": (-1, 0)}
    for (c, r), i in NETWORK.items():                  # the layout must join: every connection has its partner
        for s, (dc, dr) in dirs.items():
            nb = NETWORK.get((c + dc, r + dr))
            opp = {"N": "S", "S": "N", "E": "W", "W": "E"}[s]
            has, nb_has = s in by[i]["connects"], bool(nb) and opp in by[nb]["connects"]
            assert has == nb_has or (not has and not nb), f"roads-network does not join at {(c, r)} {s}"
    cells = [(c, r) for c in range(7) for r in range(5)]
    items = []
    for c, r in cells:
        items.append((c + r, 0, NETWORK.get((c, r), "t-grass-a"), c, r))
    items.sort()
    xs, ys = [], []
    for _, _, i, x, z in items:
        e = by[i]
        sx, sy = (x - z) * HALF_W, (x + z) * HALF_H
        w, h = e["size"]
        xs += [sx - e["anchor"][0] * w, sx + (1 - e["anchor"][0]) * w]
        ys += [sy - (1 - e["anchor"][1]) * h, sy + e["anchor"][1] * h]
    ox, oy = -min(xs) + 20, -min(ys) + 20
    img = Image.new("RGBA", (int(max(xs) - min(xs) + 40), int(max(ys) - min(ys) + 40)), BG)
    for _, _, i, x, z in items:
        e = by[i]
        sp = Image.open(os.path.join(snow, e["file"])).convert("RGBA")
        sx, sy = (x - z) * HALF_W, (x + z) * HALF_H
        img.alpha_composite(sp, (int(round(ox + sx - e["anchor"][0] * sp.width)),
                                 int(round(oy + sy - (1 - e["anchor"][1]) * sp.height))))
    img.convert("RGB").save(os.path.join(out, "roads-network.png"), optimize=True)


def demo(snow, out):
    root = os.path.join(os.path.dirname(out.rstrip("/")), "demo-root")
    shutil.rmtree(root, ignore_errors=True)
    os.makedirs(root)
    for lv in sorted(os.listdir(snow)):
        if os.path.isdir(os.path.join(snow, lv)):
            os.symlink(os.path.abspath(os.path.join(snow, lv)), os.path.join(root, lv))
    shutil.copy(os.path.join(SPR, "catalog.json"), root)  # assets/sprites-snow has no catalog of its own
    subprocess.run([sys.executable, "tools/render/demo_town.py", root, os.path.join(out, "demo_town.png")],
                   check=True, stdout=subprocess.DEVNULL)


def ground_colour(cat, snow, out):
    """The flat lit ground colour: the most common colour of the snowy t-grass-a's fully opaque pixels."""
    e = next(e for e in cat if e["id"] == "t-grass-a")
    px = [p[:3] for p in Image.open(os.path.join(snow, e["file"])).convert("RGBA").getdata() if p[3] == 255]
    top = max(set(px), key=px.count)
    txt = "#%02x%02x%02x" % top
    with open(os.path.join(os.path.dirname(os.path.abspath(out)), "ground_colour.txt"), "w") as f:
        f.write(txt + "\n")
    return txt


def main():
    ap = argparse.ArgumentParser(description="review images of the snowy sprite set")
    ap.add_argument("--snow", default="assets/sprites-snow")
    ap.add_argument("--c-sample", default=None)
    ap.add_argument("--out", default="build/snow/review")
    o = ap.parse_args()
    os.makedirs(o.out, exist_ok=True)
    cat = json.load(open(os.path.join(SPR, "catalog.json")))
    sheets(cat, o.snow, o.out)
    pairs(cat, o.snow, c_sample_dir(o.c_sample), o.out)
    network(cat, o.snow, o.out)
    demo(o.snow, o.out)
    ground_colour(cat, o.snow, o.out)
    print("review images in", o.out)


if __name__ == "__main__":
    main()
