#!/usr/bin/env python3
"""Step 15f – the seven Christmas decorations of the town (kind "seasonal", level 0, 1x1, ids x-*).

They stand on the grass behind the town from 20 December to 6 January (SleepCore `TownSeasonal.spriteIds`), are never a
night's building and have no ground plate (a small snow disc is part of some sprites for readability only). Candidates
and the owner's pick: step 15f; the seven final ids are shipped ids – never rename them.

    build/15f/recipes.json     the seven recipes
    build/15f/renders/         rendered sprites + catalog.json
    build/15f/candidates.png   contact sheet: every sprite on a grass tile, light and night background

Usage (repo root; the renderer needs the Bash sandbox DISABLED – inside it ModelIO silently loads empty models):

    python3 tools/render/seasonal.py                  # recipes + render + contact sheet
    python3 tools/render/seasonal.py --no-render      # recipes + contact sheet from existing renders
    python3 tools/render/seasonal.py --only x-tree    # render just one id (no sheet)
    python3 tools/render/seasonal.py --install        # ship: copy the 7 PNGs into assets/sprites/L0/ and add their 7
                                                      # entries to assets/sprites/catalog.json (text insert, nothing else
                                                      # touched; idempotent)
    python3 tools/render/seasonal.py --recipes-only out.json   # only write the recipes (make_snow.sh)

Needs the raw Kenney bundle (git-ignored; Holiday Kit) and Pillow. Helpers come from make_recipes.py and decorations.py
(imported, never modified).
"""
import json
import math
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_recipes import part, box, HOL        # noqa: E402
import decorations as dc                       # noqa: E402
from decorations import cone, tilted           # noqa: E402
from PIL import Image, ImageDraw               # noqa: E402

OUT = "build/15f"
SPR = "assets/sprites"
SNOW, SNOW2 = "#f4f8fb", "#dfeaf3"
RED, WOOD, WOOD_D = "#c9534b", "#a8794a", "#7a5535"

ORDER = ["x-tree", "x-snowmen", "x-stall", "x-reindeer", "x-bench", "x-pines", "x-nutcrackers"]
C = {}     # id -> (nameEN, nameSK, nameCS, parts)


def h(n, **k):
    return part(HOL + n, **k)


def cand(rid, en, sk, cs, parts):
    C[rid] = (en, sk, cs, parts)


cand("x-tree", "Christmas tree", "Vianočný stromček", "Vánoční stromeček", [
    cone(0.3, 0.3, 0.02, SNOW, seg=10),
    h("tree-decorated-snow", scale=0.5),
    h("present-a-cube", x=0.3, z=0.24, scale=0.32, rot=20), h("present-b-round", x=-0.3, z=0.26, scale=0.32),
    h("present-a-rectangle", x=0.0, z=0.36, scale=0.3), h("present-b-cube", x=-0.34, z=-0.08, scale=0.28, rot=35)])

cand("x-snowmen", "Snowmen", "Snehuliaci", "Sněhuláci", [
    cone(0.44, 0.44, 0.02, SNOW, seg=10),
    h("snowman-hat", x=-0.2, z=-0.05, scale=0.5, rot=20), h("snowman", x=0.24, z=0.14, scale=0.4, rot=-25),
    h("snow-pile", x=0.0, z=0.3, scale=0.35)])

cand("x-stall", "Christmas stall", "Vianočný stánok", "Vánoční stánek", [
    box(0.86, 0.03, 0.62, SNOW2),
    box(0.74, 0.22, 0.3, WOOD, z=0.12, y=0.03), box(0.78, 0.03, 0.34, "#c99a63", z=0.12, y=0.25),
    *[box(0.045, 0.5, 0.045, WOOD_D, x=sx * 0.36, z=sz * 0.26, y=0.03) for sx in (-1, 1) for sz in (-1, 1)],
    box(0.7, 0.34, 0.03, "#8a5f3a", z=-0.27, y=0.03),
    tilted(box(0.94, 0.04, 0.7, RED, y=0.5, z=0.0), pitch=-12, pivot=[0, 0, 0]),
    tilted(box(0.94, 0.04, 0.7, SNOW, y=0.54, z=0.0), pitch=-12, pivot=[0, 0, 0]),
    h("wreath-decorated", x=0.0, z=-0.24, y=0.2, scale=0.4, rot=0),
    h("lights-colored", x=0.0, z=0.3, y=0.4, scale=0.85),
    h("present-a-cube", x=-0.22, z=0.12, y=0.25, scale=0.2), h("present-b-round", x=0.0, z=0.12, y=0.25, scale=0.2),
    h("gingerbread-man", x=0.24, z=0.14, y=0.25, scale=0.5),
    h("candy-cane-red", x=-0.5, z=0.36, scale=0.5), h("tree-snow-c", x=0.5, z=0.3, scale=0.18)])

cand("x-reindeer", "Reindeer with a sleigh", "Sob so saňami", "Sob se saněmi", [
    cone(0.46, 0.46, 0.02, SNOW, seg=10),
    h("reindeer", x=0.3, z=0.02, scale=0.6, rot=90), h("sled", x=-0.22, z=0.0, scale=0.65, rot=90),
    h("present-a-cube", x=-0.2, z=0.0, y=0.1, scale=0.28), h("present-b-round", x=-0.14, z=0.14, y=0.1, scale=0.24),
    h("snow-pile", x=-0.05, z=-0.32, scale=0.3)])

cand("x-bench", "Bench with a lantern", "Lavička s lampášom", "Lavička s lucernou", [
    cone(0.46, 0.46, 0.02, SNOW, seg=10),
    h("bench", z=0.05, scale=0.55), box(0.5, 0.025, 0.2, SNOW, z=0.05, y=0.2),
    h("lantern", x=0.4, z=-0.12, scale=0.34), h("snow-pile", x=-0.28, z=-0.2, scale=0.34),
    h("tree-snow-c", x=-0.4, z=0.3, scale=0.2)])

cand("x-pines", "Pines with lights", "Smrečky so svetielkami", "Smrčky se světýlky", [
    h("tree-snow-a", x=-0.18, z=-0.12, scale=0.3), h("tree-snow-b", x=0.24, z=-0.05, scale=0.26),
    h("tree-snow-c", x=0.0, z=0.28, scale=0.2),
    h("lights-red", x=-0.1, z=0.15, y=0.18, scale=0.5, rot=30), h("lights-green", x=0.2, z=0.1, y=0.3, scale=0.5, rot=-40),
    h("snow-pile", x=0.0, z=0.0, scale=0.55), h("gingerbread-man", x=-0.3, z=0.34, scale=0.6),
    h("candy-cane-red", x=0.34, z=0.34, scale=0.5)])

cand("x-nutcrackers", "Nutcrackers", "Luskáčikovia", "Louskáčci", [
    cone(0.46, 0.46, 0.02, SNOW, seg=10),
    h("nutcracker", x=-0.3, z=0.0, scale=0.55, rot=0), h("nutcracker", x=0.3, z=0.0, scale=0.55, rot=0),
    h("lights-colored", x=0.0, z=0.0, y=0.6, scale=0.7), h("wreath-decorated", x=-0.02, z=0.02, y=0.3, scale=0.4),
    h("candy-cane-red", x=-0.14, z=0.28, scale=0.5), h("candy-cane-green", x=0.14, z=0.28, scale=0.5),
    h("snow-pile", x=0.0, z=-0.3, scale=0.3)])


def recipes():
    return [{"id": rid, "level": 0, "kind": "seasonal", "nameSK": C[rid][1], "nameEN": C[rid][0], "nameCS": C[rid][2],
             "footprint": [1, 1], "parts": C[rid][3]} for rid in ORDER]


def contact_sheet(rend, ids, cat, grass):
    cols, cw, ch = 2, 760, 400
    rows = (len(ids) + cols - 1) // cols
    img = Image.new("RGBA", (cols * cw, rows * ch), (255, 255, 255, 255))
    d = ImageDraw.Draw(img)
    f1, f2 = dc.font(24), dc.font(19)
    for i, rid in enumerate(ids):
        x0, y0 = (i % cols) * cw, (i // cols) * ch
        for k, bg in enumerate(((236, 242, 248, 255), (24, 30, 58, 255))):
            cell = Image.new("RGBA", (cw // 2, ch), bg)
            dc.paste(cell, SPR, grass, cell.width / 2, ch * 0.7)
            dc.paste(cell, rend, cat[rid], cell.width / 2, ch * 0.7)
            img.alpha_composite(cell, (x0 + k * cw // 2, y0))
        e = cat[rid]
        d.text((x0 + 10, y0 + 6), f"{i + 1:02d}  {rid}", fill=(20, 20, 30), font=f1)
        d.text((x0 + 10, y0 + 36), f"{e['nameEN']} / {e['nameSK']} / {e['nameCS']}", fill=(60, 60, 80), font=f2)
        d.rectangle([x0, y0, x0 + cw - 1, y0 + ch - 1], outline=(150, 150, 160))
    img.convert("RGB").save(f"{OUT}/candidates.png")


def install():
    """Copy the rendered PNGs into assets/sprites/L0 and insert their catalog entries as TEXT (the existing file stays
    byte-identical). New files sort among the L0 entries by `file`; here they all start with L0/x- and go after the
    last L0/ entry that sorts before them."""
    import shutil
    rend = json.load(open(f"{OUT}/renders/catalog.json"))
    have = {e["id"] for e in json.load(open(f"{SPR}/catalog.json"))}
    path = f"{SPR}/catalog.json"
    text = open(path, encoding="utf-8").read()
    n = 0
    for e in sorted((e for e in rend if e["id"] in ORDER and e["id"] not in have), key=lambda e: e["file"]):
        en, sk, cs, _ = C[e["id"]]
        e["nameEN"], e["nameSK"], e["nameCS"] = en, sk, cs
        shutil.copyfile(f"{OUT}/renders/{e['file']}", f"{SPR}/{e['file']}")
        block = json.dumps(e, indent=2, sort_keys=True, ensure_ascii=False, separators=(",", " : ")).replace("/", "\\/")
        block = "\n".join("  " + ln for ln in block.split("\n"))
        # insert before the first entry whose file sorts after ours (the catalog is sorted by file)
        import re
        files = [(m.start(), m.group(1).replace("\\/", "/")) for m in re.finditer(r'^    "file" : "([^"]+)"', text, re.M)]
        after = next((p for p, f in files if f > e["file"]), None)
        if after is None:
            end = text.rstrip().rfind("\n]")
            text = text[:end] + ",\n" + block + text[end:]
        else:
            start = text.rfind("\n  {", 0, after) + 1
            text = text[:start] + block + ",\n" + text[start:]
        n += 1
    if not n:
        print("nothing to install")
        return
    open(path, "w", encoding="utf-8").write(text)
    print("installed", n, "sprites")


def main():
    args = sys.argv[1:]
    if "--install" in args:
        return install()
    if "--recipes-only" in args:
        json.dump(recipes(), open(args[args.index("--recipes-only") + 1], "w"), indent=1, ensure_ascii=False)
        return
    os.makedirs(OUT + "/renders", exist_ok=True)
    rc = recipes()
    json.dump(rc, open(f"{OUT}/recipes.json", "w"), indent=1, ensure_ascii=False)
    print(f"{OUT}/recipes.json", len(rc), "recipes")
    only = args[args.index("--only") + 1] if "--only" in args else None
    if "--no-render" not in args:
        cmd = ["swift", "tools/render/render_sprites.swift", f"{OUT}/recipes.json", f"{OUT}/renders"] + ([only] if only else [])
        print(" ".join(cmd))
        subprocess.run(cmd, check=True)
    if only:
        return
    rend = f"{OUT}/renders"
    cat, scat = dc.load_cat(rend), dc.load_cat(SPR)
    contact_sheet(rend, ORDER, cat, scat["t-grass-a"])
    print("contact sheet written to", OUT)


if __name__ == "__main__":
    main()
