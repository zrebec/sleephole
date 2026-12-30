#!/usr/bin/env python3
"""Step 18a – the 20 new buildings of build 18 ("a colourful town"), the one recipe source for all of them.

The geometry lives in l3_sport.py, l3_civic.py, l3_park.py, l3_castle_ba.py (+ l3_castle.py) and l3_observatory.py
(the candidates the owner picked; he approved the looks). This script only gives them their shipped ids, levels and
names. The 20 ids are persisted – never rename them.

    build/town-buildings/obj/           solids and recoloured pieces the recipes need (generated, deterministic)
    build/town-buildings/recipes.json   the 20 recipes
    build/town-buildings/renders/       rendered sprites + catalog.json

Usage (repo root; the renderer needs the Bash sandbox DISABLED – inside it ModelIO silently loads empty models):

    python3 tools/render/town_buildings.py                  # recipes + render
    python3 tools/render/town_buildings.py --only l3-hotel-a   # render just one id (or "a,b"), the others are kept
    python3 tools/render/town_buildings.py --install        # ship: PNGs (losslessly recompressed) into
                                                            # assets/sprites/L3|L4 and their entries into
                                                            # assets/sprites/catalog.json (text insert, nothing else
                                                            # touched; ids already there are left alone)
    python3 tools/render/town_buildings.py --recipes-only out.json   # only write the recipes (make_snow.sh)

Needs the raw Kenney bundle (git-ignored) and Pillow.
"""
import io
import json
import os
import re
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import l3_castle                    # noqa: E402
import l3_castle_ba                 # noqa: E402
import l3_civic                     # noqa: E402
import l3_observatory               # noqa: E402
import l3_park                      # noqa: E402
import l3_sport                     # noqa: E402
from PIL import Image               # noqa: E402

OUT = "build/town-buildings"
SPR = "assets/sprites"
FILE_KEYS = ("file", "fileEN", "fileCS")

#        id                  level  source id            nameSK, nameCS, nameEN
TABLE = [
    ("l3-stadium-a", 3, "cand-stadium-a", "Futbalový štadión", "Fotbalový stadion", "Football stadium"),
    ("l3-stadium-b", 3, "cand-stadium-b", "Futbalový štadión", "Fotbalový stadion", "Football stadium"),
    ("l3-sports-hall-a", 3, "cand-sporthall-a", "Športová hala", "Sportovní hala", "Sports hall"),
    ("l3-sports-hall-b", 3, "cand-sporthall-b", "Športová hala", "Sportovní hala", "Sports hall"),
    ("l3-pool-outdoor", 3, "cand-pool-a", "Kúpalisko", "Koupaliště", "Outdoor pool"),
    ("l3-pool-indoor", 3, "cand-pool-b", "Plaváreň", "Krytý bazén", "Indoor pool"),
    ("l3-station-a", 3, "cand-station-a", "Železničná stanica", "Nádraží", "Railway station"),
    ("l3-station-b", 3, "cand-station-b", "Železničná stanica", "Nádraží", "Railway station"),
    ("l3-cinema-a", 3, "cand-cinema-a", "Kino", "Kino", "Cinema"),
    ("l3-cinema-b", 3, "cand-cinema-b", "Kino", "Kino", "Cinema"),
    ("l3-post-office-a", 3, "cand-post-a", "Pošta", "Pošta", "Post office"),
    ("l3-post-office-b", 3, "cand-post-b", "Pošta", "Pošta", "Post office"),
    ("l3-hotel-a", 3, "cand-hotel-a", "Hotel", "Hotel", "Hotel"),
    ("l3-hotel-b", 3, "cand-hotel-b", "Hotel", "Hotel", "Hotel"),
    ("l3-church-a", 3, "cand-church-a", "Kostol", "Kostel", "Church"),
    ("l3-church-b", 3, "cand-church-b", "Kostol", "Kostel", "Church"),
    ("l3-observatory", 3, "cand-observatory", "Hvezdáreň", "Hvězdárna", "Observatory"),
    ("l4-amusement-park", 4, "cand-park", "Zábavný park", "Zábavní park", "Amusement park"),
    ("l4-castle-a", 4, "cand-castle-ba-a", "Hrad", "Hrad", "Castle"),      # red roofs
    ("l4-castle-b", 4, "cand-castle-ba-b", "Hrad", "Hrad", "Castle"),      # blue roofs
]
IDS = [t[0] for t in TABLE]


def recipes():
    """Builds the 20 recipes; the solids they point to are written under OUT/obj on the way."""
    for m in (l3_civic, l3_castle, l3_park, l3_observatory):     # l3_castle's OUT also serves l3_castle_ba
        m.OUT = OUT
    l3_castle.mesh.n = 0                                         # the castles' rocks are numbered in build order
    src = {r["id"]: r for r in (*l3_sport.recipes(), *l3_civic.recipes(), *l3_park.build(),
                                l3_castle_ba.recipe("a"), l3_castle_ba.recipe("b"), l3_observatory.recipe())}
    out = []
    for rid, level, cand, sk, cs, en in TABLE:
        c = src[cand]
        r = {"id": rid, "level": level, "kind": "building", "nameSK": sk, "nameEN": en, "nameCS": cs,
             "footprint": c["footprint"], "parts": c["parts"]}
        if c.get("signs"):
            # no language variant whose text equals the Slovak one (HOTEL): it would be the same picture twice
            r["signs"] = [{k: v for k, v in s.items() if k not in ("textEN", "textCS") or v != s["text"]}
                          for s in c["signs"]]
        out.append(r)
    assert "l3-candidates" not in json.dumps(out), "a recipe still points into build/l3-candidates"
    return out


# ───────────────────────── install ─────────────────────────
def chunks(data):
    i = 8
    while i < len(data):
        n = struct.unpack(">I", data[i:i + 4])[0]
        yield data[i + 4:i + 8], data[i:i + 12 + n]
        i += 12 + n


def recompress(data):
    """The same picture in fewer bytes: the image data is filtered and deflated again by Pillow (optimize=True) and put
    back between the renderer's own chunks (IHDR, sRGB, eXIf), so colour type and metadata stay as they were."""
    im = Image.open(io.BytesIO(data))
    im.load()
    buf = io.BytesIO()
    im.save(buf, "PNG", optimize=True)
    new = buf.getvalue()
    old_head, new_head = dict(chunks(data))[b"IHDR"], dict(chunks(new))[b"IHDR"]
    assert old_head == new_head, "Pillow changed the image type"
    idat = b"".join(raw for typ, raw in chunks(new) if typ == b"IDAT")
    out, placed = data[:8], False
    for typ, raw in chunks(data):
        if typ != b"IDAT":
            out += raw
        elif not placed:
            out, placed = out + idat, True
    check = Image.open(io.BytesIO(out))
    assert (check.mode, check.size, check.tobytes()) == (im.mode, im.size, im.tobytes()), "pixels changed"
    return out if len(out) < len(data) else data


def entry_text(e):
    block = json.dumps(e, indent=2, sort_keys=True, ensure_ascii=False, separators=(",", " : ")).replace("/", "\\/")
    return "\n".join("  " + ln for ln in block.split("\n"))


def install():
    """PNGs into assets/sprites/L3|L4; catalog entries inserted as TEXT in the catalog's (level, id) order, so every
    existing line stays byte-identical."""
    rend = {e["id"]: e for e in json.load(open(f"{OUT}/renders/catalog.json"))}
    missing = [i for i in IDS if i not in rend]
    assert not missing, f"not rendered: {missing}"
    path = f"{SPR}/catalog.json"
    text = open(path, encoding="utf-8").read()
    have = {e["id"] for e in json.loads(text)}
    new = sorted((rend[i] for i in IDS if i not in have), key=lambda e: (e["level"], e["id"]))
    before = after = 0
    for e in new:
        for k in FILE_KEYS:
            if e.get(k):
                data = open(f"{OUT}/renders/{e[k]}", "rb").read()
                small = recompress(data)
                open(f"{SPR}/{e[k]}", "wb").write(small)
                before, after = before + len(data), after + len(small)
        cat = json.loads(text)
        starts = [m.start() for m in re.finditer(r"^  \{$", text, re.M)]
        assert len(starts) == len(cat), "unexpected catalog layout"
        at = next((i for i, o in enumerate(cat) if (o["level"], o["id"]) > (e["level"], e["id"])), None)
        if at is None:
            end = text.rstrip().rfind("\n]")
            text = text[:end] + ",\n" + entry_text(e) + text[end:]
        else:
            text = text[:starts[at]] + entry_text(e) + ",\n" + text[starts[at]:]
    if not new:
        print("nothing to install")
        return
    open(path, "w", encoding="utf-8").write(text)
    print(f"installed {len(new)} sprites; PNG bytes {before} -> {after}")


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
    cmd = ["swift", "tools/render/render_sprites.swift", f"{OUT}/recipes.json", f"{OUT}/renders"] + ([only] if only else [])
    env = {**os.environ, "DEVELOPER_DIR": "/Applications/Xcode.app/Contents/Developer"}
    print(" ".join(cmd), flush=True)
    subprocess.run(cmd, check=True, env=env)


if __name__ == "__main__":
    main()
