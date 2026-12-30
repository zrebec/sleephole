#!/usr/bin/env python3
"""Step 18a – review pictures of the 20 new buildings, drawn from the SHIPPED sprites (town_buildings.TABLE).

    build/review-18/sheet-summer.png   every new sprite with its id, all at one scale
    build/review-18/town-summer.png    a grown town, the new buildings among old ones (projection and draw order of
                                       demo_town.py; a 2x4 lot stands in the EAST half of its block, front to +x)

usage (repo root): python3 tools/render/town_review.py [--snow]
--snow draws the same from the snowy twins (assets/sprites-snow) into sheet-winter.png / town-winter.png.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from town_buildings import IDS                  # noqa: E402
from PIL import Image, ImageDraw, ImageFont     # noqa: E402

SNOW = "--snow" in sys.argv
DIR = "assets/sprites-snow" if SNOW else "assets/sprites"
SEASON = "winter" if SNOW else "summer"
OUT = "build/review-18"
BG = (226, 234, 244, 255) if SNOW else (236, 240, 232, 255)
PPU = 181.0
HW, HH = 0.70710678 * PPU, 0.35355339 * PPU
BLOCK = 5       # 4 tiles + 1 road
CAT = {e["id"]: e for e in json.load(open("assets/sprites/catalog.json"))}


def sprite(sid):
    return Image.open(f"{DIR}/{CAT[sid]['file']}").convert("RGBA")


def sheet():
    try:
        font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Bold.ttf", 30)
    except OSError:
        font = ImageFont.load_default()
    cols, pad, label = 4, 16, 44
    cells = [(i, sprite(i)) for i in IDS]
    cw = max(s.width for _, s in cells) + pad
    rows = [cells[i:i + cols] for i in range(0, len(cells), cols)]
    img = Image.new("RGBA", (cols * cw, sum(max(s.height for _, s in r) + label + pad for r in rows)), BG)
    d = ImageDraw.Draw(img)
    y = 0
    for r in rows:
        h = max(s.height for _, s in r)
        for k, (sid, s) in enumerate(r):
            img.alpha_composite(s, (k * cw + (cw - s.width) // 2, y + h - s.height))
            d.text((k * cw + pad, y + h + 6), f"{sid}  {CAT[sid]['footprint'][0]}x{CAT[sid]['footprint'][1]}",
                   fill=(30, 30, 40), font=font)
        y += h + label + pad
    img.convert("RGB").save(f"{OUT}/sheet-{SEASON}.png")
    print(f"{OUT}/sheet-{SEASON}.png", img.size)


# one entry per block, block columns x rows = 4 x 3. A str fills the 4x4 block; ("E", new 2x4, two western 2x2 lots);
# a list = four 2x2 lots (NW, NE, SW, SE), "h" = a lot with four 1x1 houses
BLOCKS = [
    [["l3-church-a", "l3-townhall", "h", "l3-hotel-a"], "l4-castle-a",
     ["l3-cinema-b", "l2-library-b", "l3-post-office-b", "h"], "l4-castle-b"],
    [("E", "l3-station-a", "l3-station-b", "l3-hotel-b"), ["l3-observatory", "l4-sky-a-0", "l2-park-pond", "l3-church-b"],
     "l4-amusement-park", ["l3-pool-indoor", "l3-school", "h", "l3-sports-hall-b"]],
    [["l3-pool-outdoor", "l3-hospital", "l3-sports-hall-a", "l2-park-fountain"], "l3-stadium-a",
     ("E", "l3-stadium-b", "l3-police", "l3-cinema-a"), ["l3-post-office-a", "l3-firestation", "h", "l2-museum-a"]],
]
HOUSES = ["l1-house-a-0", "l1-house-d-a", "l1-house-h-a", "l1-house-n-a"]


def town():
    ncol, nrow = len(BLOCKS[0]), len(BLOCKS)
    cols, rows = ncol * BLOCK - 1, nrow * BLOCK - 1
    items = []          # (depth, layer, sprite id, x, z)

    def put(sid, c, r):
        e = CAT[sid]
        fw, fd = e["footprint"]
        items.append(((c + fw - 1) + (r + fd - 1), 0 if e["kind"] in ("terrain", "road") else 1, sid,
                      c + (fw - 1) / 2, r + (fd - 1) / 2))

    road = {(c, r) for c in range(cols) for r in range(rows) if c % BLOCK == 4 or r % BLOCK == 4}
    by_conn = {e["connects"]: e["id"] for e in CAT.values()
               if e["kind"] == "road" and e.get("connects") and e["id"].startswith("t-road") and "crossing" not in e["id"]}
    for c in range(cols):
        for r in range(rows):
            if (c, r) in road:
                k = "".join(d for d, (a, b) in (("N", (0, -1)), ("E", (1, 0)), ("S", (0, 1)), ("W", (-1, 0)))
                            if (c + a, r + b) in road)
                put(by_conn.get(k, by_conn.get("NS" if c % BLOCK == 4 else "EW", "t-road-crossroad-nesw")), c, r)
            else:
                put("t-grass-a" if (c * 7 + r * 3) % 2 else "t-grass-b", c, r)
    quads = ((0, 0), (2, 0), (0, 2), (2, 2))
    for j, line in enumerate(BLOCKS):
        for i, block in enumerate(line):
            c, r = i * BLOCK, j * BLOCK
            if isinstance(block, str):
                put(block, c, r)
                continue
            if isinstance(block, tuple):
                put(block[1], c + 2, r)
                lots = [(block[2], (0, 0)), (block[3], (0, 2))]
            else:
                lots = list(zip(block, quads))
            for sid, (dc, dr) in lots:
                if sid == "h":
                    for hid, (a, b) in zip(HOUSES, ((0, 0), (1, 0), (0, 1), (1, 1))):
                        put(hid, c + dc + a, r + dr + b)
                else:
                    put(sid, c + dc, r + dr)
    used = [s for line in BLOCKS for b in line for s in ([b] if isinstance(b, str) else b)]
    assert set(IDS) <= set(used), sorted(set(IDS) - set(used))
    items.sort(key=lambda t: (t[0], t[1]))
    placed, xs, ys = [], [], []
    for _, _, sid, x, z in items:
        e = CAT[sid]
        w, h = e["size"]
        left, top = (x - z) * HW - e["anchor"][0] * w, (x + z) * HH - (1 - e["anchor"][1]) * h
        placed.append((sid, left, top))
        xs += [left, left + w]
        ys += [top, top + h]
    ox, oy = -min(xs) + 10, -min(ys) + 10
    img = Image.new("RGBA", (int(max(xs) - min(xs) + 20), int(max(ys) - min(ys) + 20)), BG)
    cache = {}
    for sid, left, top in placed:
        if sid not in cache:
            cache[sid] = sprite(sid)
        img.alpha_composite(cache[sid], (int(round(ox + left)), int(round(oy + top))))
    if img.width > 3200:
        img = img.resize((3200, round(img.height * 3200 / img.width)), Image.LANCZOS)
    img.convert("RGB").save(f"{OUT}/town-{SEASON}.png")
    print(f"{OUT}/town-{SEASON}.png", img.size)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    sheet()
    town()
