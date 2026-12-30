#!/usr/bin/env python3
"""Candidate renders of new level-3 civic buildings (station, cinema, post office, hotel, church) for the owner's pick.

NOT part of recipes.json – nothing is installed into assets/sprites.

    build/l3-candidates/civic/recipes.json   the ten recipes
    build/l3-candidates/civic/obj/           small generated solids (gable roofs, pyramids, arches, discs, vaults)
    build/l3-candidates/civic/L3/            the rendered sprites (+ catalog.json)
    build/l3-candidates/civic/sheet.png      all ten at the same pixel scale + a scale row of shipped buildings

Usage (repo root; the renderer needs the Bash sandbox DISABLED – inside it ModelIO silently loads empty models):

    python3 tools/render/l3_civic.py                       # recipes + render + sheet
    python3 tools/render/l3_civic.py --only cand-post-a    # re-render one (or "a,b"), then the sheet
    python3 tools/render/l3_civic.py --no-render           # sheet from the existing renders
"""
import hashlib
import json
import math
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_recipes import part, box, plate, sign, HOL, SUB, CAR, RAC, FAN, CAR_SCALE   # noqa: E402
from PIL import Image, ImageDraw, ImageFont                                          # noqa: E402

OUT = "build/l3-candidates/civic"
TRN = "Train Kit/Models/OBJ format/"
GRV = "Graveyard Kit/Models/OBJ format/"
PLAZA, WALL, ROOF, GLASS, GLASS2, LAWN, ASPH = "#d8d5e3", "#e9e6f2", "#4a4a5e", "#7fa7d6", "#9fc3e8", "#7cc26a", "#5b5e70"
WHITE, TRIM, DARK = "#f5f3ee", "#8d89a6", "#33344a"


# ───────────────────────── generated solids ─────────────────────────
def _solid(faces, color):
    """A convex solid from vertex loops, written once as OBJ + MTL; returns the recipe `src` ("@…")."""
    key = hashlib.md5(json.dumps([faces, color, "tri"]).encode()).hexdigest()[:10]
    base = f"{OUT}/obj/s{key}"
    os.makedirs(f"{OUT}/obj", exist_ok=True)
    pts = [p for f in faces for p in f]
    mid = [sum(p[i] for p in pts) / len(pts) for i in range(3)]
    v, vn, fl = [], [], []
    for f in faces:
        n = [0.0, 0.0, 0.0]                                    # Newell normal
        for a, b in zip(f, f[1:] + f[:1]):
            n[0] += (a[1] - b[1]) * (a[2] + b[2])
            n[1] += (a[2] - b[2]) * (a[0] + b[0])
            n[2] += (a[0] - b[0]) * (a[1] + b[1])
        length = math.sqrt(sum(c * c for c in n)) or 1.0
        n = [c / length for c in n]
        centre = [sum(p[i] for p in f) / len(f) for i in range(3)]
        if sum(n[i] * (centre[i] - mid[i]) for i in range(3)) < 0:    # make every face point outwards
            f, n = f[::-1], [-c for c in n]
        vn.append("vn %.5f %.5f %.5f" % tuple(n))
        idx = []
        for p in f:
            v.append("v %.5f %.5f %.5f" % tuple(p))
            idx.append(f"{len(v)}//{len(vn)}")
        fl += [f"f {idx[0]} {idx[i]} {idx[i + 1]}" for i in range(1, len(idx) - 1)]   # own triangles
    rgb = [int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    name = os.path.basename(base)
    with open(base + ".mtl", "w") as m:
        m.write("newmtl m%s\nKd %.5f %.5f %.5f\n" % (key, *rgb))
    with open(base + ".obj", "w") as o:
        o.write(f"mtllib {name}.mtl\ng solid\nusemtl m{key}\n" + "\n".join(v + vn + fl) + "\n")
    return "@" + base


def extrude(poly, t, color, x=0.0, y=0.0, z=0.0, rot=0):
    """Convex polygon in the x/y plane, `t` thick along z (centred): faces +z at rot 0, +x at rot 90."""
    a = [[px, py, t / 2] for px, py in poly]
    b = [[px, py, -t / 2] for px, py in poly]
    n = len(poly)
    faces = [a, b] + [[a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]] for i in range(n)]
    return {"src": _solid(faces, color), "pos": [x, y, z], "rot": rot}


def arch(w, h, color, x=0.0, y=0.0, z=0.0, rot=0, t=0.02):
    """Round-headed window / door: bottom centre at (x, y, z)."""
    r, hs = w / 2, h - w / 2
    poly = [(r, 0), (r, hs)] + [(r * math.cos(a), hs + r * math.sin(a)) for a in [math.pi * i / 8 for i in range(1, 8)]] + [(-r, hs), (-r, 0)]
    return extrude(poly, t, color, x, y, z, rot)


def disc(r, color, x=0.0, y=0.0, z=0.0, rot=0, t=0.02):
    return extrude([(r * math.cos(2 * math.pi * i / 20), r * math.sin(2 * math.pi * i / 20)) for i in range(20)], t, color, x, y, z, rot)


def clock(x, y, z, rot=0, r=0.11):
    """A clock face whose centre is (x, y, z) on a wall facing +z (rot 0) or +x (rot 90)."""
    nx, nz = (0, 1) if rot == 0 else (1, 0)
    at = lambda d: (x + nx * d, z + nz * d)
    out = []
    for rr, col, d in ((r, DARK, 0.0), (r * 0.82, "#ffffff", 0.008)):
        px, pz = at(d)
        out.append(disc(rr, col, px, y, pz, rot))
    px, pz = at(0.022)
    out.append(extrude([(-0.009, 0), (0.009, 0), (0.009, r * 0.68), (-0.009, r * 0.68)], 0.006, DARK, px, y, pz, rot))
    out.append(extrude([(0, -0.009), (r * 0.5, -0.009), (r * 0.5, 0.009), (0, 0.009)], 0.006, DARK, px, y, pz, rot))
    return out


def gable(w, rise, length, roof, wall, x=0.0, y=0.0, z=0.0, rot=0, over=0.06, th=0.05):
    """Pitched roof over a w (x) × length (z) body whose top is at y; ridge along z (rot 0) or along x (rot 90)."""
    h = w / 2
    k = rise / h
    out = [extrude([(-h, 0), (h, 0), (0, rise)], length - 0.004, wall, x, y, z, rot)]
    for s in (-1, 1):
        poly = [(s * (h + over), -over * k), (0, rise), (0, rise + th), (s * (h + over), -over * k + th)]
        out.append(extrude(poly, length + 2 * over, roof, x, y, z, rot))
    return out


def pyramid(w, h, color, x=0.0, y=0.0, z=0.0, d=None):
    a, b = w / 2, (d or w) / 2
    base = [[-a, 0, -b], [a, 0, -b], [a, 0, b], [-a, 0, b]]
    apex = [0, h, 0]
    faces = [base] + [[base[i], base[(i + 1) % 4], apex] for i in range(4)]
    return {"src": _solid(faces, color), "pos": [x, y, z]}


def cross(x, y, z, color="#e0b64a", s=1.0):
    return [box(0.03 * s, 0.24 * s, 0.03 * s, color, x=x, z=z, y=y),
            box(0.14 * s, 0.03 * s, 0.03 * s, color, x=x, z=z, y=y + 0.14 * s)]


def cyl(r, h, color, x=0.0, z=0.0, y=0.0, seg=12, top=None):
    return {"cone": [r, r if top is None else top, h], "color": color, "pos": [x, y, z], "segments": seg}


def ball(r, color, x=0.0, z=0.0, y=0.0):
    return {"sphere": r, "color": color, "pos": [x, y, z], "segments": 8}


# faces: a window on a wall facing +z (front) or +x (side); (x, z) = a point ON the wall
def win_f(x, y, z, w, h, color=GLASS, frame=WHITE):
    return [box(w + 0.03, h + 0.03, 0.012, frame, x=x, z=z + 0.006, y=y - 0.015), box(w, h, 0.012, color, x=x, z=z + 0.012, y=y)]


def win_s(x, y, z, w, h, color=GLASS, frame=WHITE):
    return [box(0.012, h + 0.03, w + 0.03, frame, x=x + 0.006, z=z, y=y - 0.015), box(0.012, h, w, color, x=x + 0.012, z=z, y=y)]


def lamp(x, z, y=0.03):
    """A small street lamp: post + warm lantern."""
    return [box(0.022, 0.36, 0.022, DARK, x=x, z=z, y=y), box(0.07, 0.07, 0.07, "#ffd66b", x=x, z=z, y=y + 0.36),
            box(0.09, 0.02, 0.09, DARK, x=x, z=z, y=y + 0.43)]


def bench(x, z, rot=0, y=0.03):
    return part(HOL + "bench", x=x, z=z, y=y, rot=rot, scale=0.24)


def tree(x, z, big=True, y=0.0):
    return part(SUB + ("tree-large" if big else "tree-small"), x=x, z=z, y=y)


def car(name, x, z, rot=0, y=0.03):
    return part(CAR + name, x=x, z=z, y=y, rot=rot, scale=CAR_SCALE)


def yellow_van(x, z, rot=0, y=0.03):
    """Car Kit `delivery` with the green swatch of its colormap painted post-office yellow (a copy under OUT/obj)."""
    d = f"{OUT}/obj/van"
    src = "assets/Kenney Game Assets All-in-1 3/3D assets/" + CAR
    os.makedirs(d + "/Textures", exist_ok=True)
    for f in ("delivery.obj", "delivery.mtl"):
        with open(src + f, "rb") as a, open(f"{d}/{f}", "wb") as b:
            b.write(a.read())
    im = Image.open(src + "Textures/colormap.png").convert("RGBA")
    im.paste(im.crop((64, 384, 128, 512)), (192, 128))
    im.save(d + "/Textures/colormap.png")
    return {"src": f"@{d}/delivery", "pos": [x, y, z], "rot": rot, "scale": CAR_SCALE}


def flat(parts):
    out = []
    for p in parts:
        out += flat(p) if isinstance(p, list) else [p]
    return out


C = []


def cand(rid, sk, en, cs, label, parts, signs=None, fp=(2, 2)):
    r = {"id": rid, "level": 3, "kind": "building", "nameSK": sk, "nameEN": en, "nameCS": cs, "footprint": list(fp),
         "parts": flat(parts), "label": label}
    if signs:
        r["signs"] = signs
    C.append(r)


def sg(sk, en, cs, color, pos, rot=0, text_color="#ffffff", width=None):
    s = {**sign({"sk": sk, "en": en, "cs": cs}, color, text_color=text_color), "pos": pos, "rot": rot}
    if width:
        s["width"] = width
    return s


# ───────────────────────── railway station ─────────────────────────
def track(x, z0, z1):
    """Ballast, sleepers and two rails along z."""
    zc, length = (z0 + z1) / 2, z1 - z0
    out = [box(0.54, 0.03, length, "#8f8a92", x=x, z=zc, y=0.02)]
    n = int(length / 0.16)
    out += [box(0.44, 0.025, 0.065, "#7a5535", x=x, z=z0 + (i + 0.5) * length / n, y=0.045) for i in range(n)]
    out += [box(0.028, 0.03, length, "#c9ccda", x=x + s * 0.13, z=zc, y=0.065) for s in (-1, 1)]
    return out


def station_a():
    brick, cream, roof = "#d98e63", "#f3e6cc", "#4f5d7a"
    bx = -0.6                                                         # main building centre
    p = [box(1.96, 0.03, 3.96, PLAZA), *track(0.68, -1.97, 1.97),
         # building
         box(0.7, 0.09, 2.24, TRIM, x=bx, z=-0.28, y=0.03), box(0.64, 0.56, 2.18, brick, x=bx, z=-0.28, y=0.12),
         box(0.68, 0.035, 2.22, cream, x=bx, z=-0.28, y=0.39), box(0.68, 0.045, 2.22, cream, x=bx, z=-0.28, y=0.67),
         *gable(0.66, 0.3, 2.2, roof, brick, x=bx, z=-0.28, y=0.71, over=0.05)]
    face = bx + 0.32
    for z in (-1.18, -0.94, 0.38, 0.62):
        p += [arch(0.13, 0.24, cream, face + 0.008, 0.12, z, 90), arch(0.09, 0.2, "#5d86b8", face + 0.018, 0.12, z, 90),
              *win_s(face, 0.47, z, 0.1, 0.14, frame=cream)]
    # end wall (front)
    p += [*win_f(bx - 0.17, 0.17, 0.81, 0.11, 0.17, frame=cream), *win_f(bx + 0.17, 0.17, 0.81, 0.11, 0.17, frame=cream),
          disc(0.075, cream, bx, 0.82, 0.817), disc(0.052, "#5d86b8", bx, 0.82, 0.83)]
    # clock tower
    tx, tz = -0.57, -0.3
    p += [box(0.56, 1.34, 0.56, brick, x=tx, z=tz, y=0.03), box(0.62, 0.06, 0.62, cream, x=tx, z=tz, y=1.02),
          box(0.64, 0.07, 0.64, cream, x=tx, z=tz, y=1.37), pyramid(0.66, 0.55, roof, tx, 1.44, tz),
          box(0.025, 0.2, 0.025, DARK, x=tx, z=tz, y=1.96), ball(0.035, "#e0b64a", tx, tz, 2.13),
          *clock(tx + 0.28, 1.21, tz, 90, 0.14), *clock(tx, 1.21, tz + 0.28, 0, 0.14),
          arch(0.22, 0.34, cream, tx + 0.288, 0.12, tz, 90), arch(0.16, 0.3, "#6b4a35", tx + 0.298, 0.12, tz, 90),
          arch(0.1, 0.2, "#5d86b8", tx + 0.29, 0.66, tz, 90), arch(0.1, 0.2, "#5d86b8", tx, 0.66, tz + 0.29)]
    # platform with a roof
    p += [box(0.62, 0.075, 3.84, "#bdb9c9", x=0.08, z=0.0, y=0.02), box(0.035, 0.004, 3.84, "#f2c14e", x=0.355, z=0.0, y=0.095)]
    for z in (-1.45, -0.85, -0.25, 0.35):
        p += [box(0.035, 0.36, 0.035, "#2f6b52", x=0.2, z=z, y=0.095)]
    p += [box(0.42, 0.035, 2.14, "#3f8a68", x=0.16, z=-0.55, y=0.455), box(0.44, 0.025, 2.16, cream, x=0.16, z=-0.55, y=0.43),
          bench(0.04, -1.15, 90, 0.095), bench(0.04, -0.6, 90, 0.095), bench(0.06, 1.2, 90, 0.095),
          *lamp(0.25, 0.85, 0.095), *lamp(0.25, 1.7, 0.095), *lamp(0.25, -1.82, 0.095),
          box(0.02, 0.2, 0.02, DARK, x=0.02, z=0.86, y=0.095), box(0.02, 0.2, 0.02, DARK, x=0.02, z=1.02, y=0.095),
          box(0.03, 0.15, 0.22, "#24548c", x=0.02, z=0.94, y=0.23), box(0.004, 0.02, 0.16, WHITE, x=0.038, z=0.94, y=0.33),
          box(0.004, 0.02, 0.16, WHITE, x=0.038, z=0.94, y=0.28)]
    # forecourt
    p += [box(0.7, 0.012, 1.0, LAWN, x=-0.6, z=1.4, y=0.03), tree(-0.82, 1.15), tree(-0.82, 1.72), tree(-0.5, 1.74, False),
          bench(-0.45, 1.3, 90), tree(-0.82, -1.7), tree(-0.5, -1.75, False)]
    # train: steam locomotive in front, two coaches behind
    s, ry = 0.36, 0.085
    p += [part(TRN + "train-locomotive-a", x=0.68, z=1.15, y=ry, scale=s, center=True),
          part(TRN + "train-locomotive-passenger-a", x=0.68, z=0.12, y=ry, scale=s, center=True),
          part(TRN + "train-locomotive-passenger-a", x=0.68, z=-0.87, y=ry, scale=s, center=True)]
    cand("cand-station-a", "Železničná stanica", "Railway station", "Nádraží", "station A – historic, 2×4", p,
         [sg("STANICA", "STATION", "NÁDRAŽÍ", "#24548c", [bx, 0.55, 0.832])], fp=(2, 4))


def station_b():
    frame, hall = "#f5f3ee", "#9fc3e8"
    cx, z0, z1 = -0.42, -0.82, 0.42
    w, length, wh, rise = 1.0, z1 - z0, 0.5, 0.36
    zc = (z0 + z1) / 2
    half = w / 2
    arc = lambda r, ry: [(r * math.cos(math.pi * i / 12), ry * math.sin(math.pi * i / 12)) for i in range(13)]
    p = [box(1.96, 0.03, 1.96, PLAZA), *track(0.66, -0.97, 0.97),
         box(w + 0.06, 0.07, length + 0.06, TRIM, x=cx, z=zc, y=0.03), box(w, wh - 0.07, length, hall, x=cx, z=zc, y=0.1),
         extrude(arc(half, rise), length, hall, cx, wh + 0.03, zc)]
    for z in (z0, zc - 0.21, zc + 0.21, z1):                          # white ribs
        p.append(extrude(arc(half + 0.035, rise + 0.035), 0.05, frame, cx, wh + 0.03, z - (0.025 if z == z1 else -0.025 if z == z0 else 0)))
    front = z1 + 0.028                                                # glass gable over the front rib
    p += [extrude(arc(half - 0.04, rise - 0.035), 0.012, hall, cx, wh + 0.03, front)]
    p += [box(0.014, rise - 0.04, 0.012, frame, x=cx + dx, z=front + 0.008, y=wh + 0.03) for dx in (-0.24, 0.0, 0.24)]
    p += [box(w + 0.05, 0.05, 0.05, frame, x=cx, z=z1, y=wh)]
    for dx in (-0.48, -0.24, 0.24, 0.48):
        p.append(box(0.025, wh - 0.05, 0.025, frame, x=cx + dx, z=z1 + 0.005, y=0.08))
    for z in (-0.62, -0.41, -0.2, 0.01, 0.22):
        p.append(box(0.025, wh - 0.05, 0.025, frame, x=cx + half + 0.002, z=z, y=0.08))
    p += [box(0.026, 0.03, length, frame, x=cx + half + 0.002, z=zc, y=wh + 0.0)]
    # entrance
    p += [box(0.38, 0.32, 0.03, "#5d86b8", x=cx, z=z1 + 0.012, y=0.05), box(0.016, 0.32, 0.035, frame, x=cx, z=z1 + 0.016, y=0.05),
          box(0.56, 0.03, 0.2, frame, x=cx, z=z1 + 0.11, y=0.38)]
    # platform
    p += [box(0.36, 0.07, 1.9, "#bdb9c9", x=0.21, z=0.0, y=0.02), box(0.03, 0.004, 1.9, "#f2c14e", x=0.37, z=0.0, y=0.09),
          box(0.03, 0.34, 0.03, DARK, x=0.21, z=-0.55, y=0.09), box(0.03, 0.34, 0.03, DARK, x=0.21, z=0.15, y=0.09),
          box(0.3, 0.035, 0.98, frame, x=0.22, z=-0.2, y=0.43),
          bench(0.17, -0.2, 90, 0.09), *lamp(0.27, 0.72, 0.09),
          part(TRN + "train-electric-city-a", x=0.66, z=0.22, y=0.085, scale=0.38, center=True)]
    p += [tree(-0.8, 0.82), part(SUB + "planter", x=-0.12, z=0.86, y=0.03), bench(-0.45, 0.85), tree(-0.82, -0.92, False)]
    cand("cand-station-b", "Železničná stanica", "Railway station", "Nádraží", "station B – modern stop, 2×2", p,
         [sg("STANICA", "STATION", "NÁDRAŽÍ", "#24548c", [cx, 0.53, 0.5])])


# ───────────────────────── cinema ─────────────────────────
POSTERS = ("#e8574a", "#f2c14e", "#3fa58a", "#8a5fc0", "#3f7fd0")


def poster_f(x, y, z, color, w=0.2, h=0.28):
    return [box(w + 0.035, h + 0.035, 0.014, "#f7e7b0", x=x, z=z + 0.007, y=y - 0.0175), box(w, h, 0.014, color, x=x, z=z + 0.013, y=y),
            disc(w * 0.22, "#fff3d6", x, y + h * 0.62, z + 0.022), box(w * 0.7, 0.035, 0.006, DARK, x=x, z=z + 0.022, y=y + 0.05)]


def poster_s(x, y, z, color, w=0.2, h=0.28):
    return [box(0.014, h + 0.035, w + 0.035, "#f7e7b0", x=x + 0.007, z=z, y=y - 0.0175), box(0.014, h, w, color, x=x + 0.013, z=z, y=y),
            disc(w * 0.22, "#fff3d6", x + 0.022, y + h * 0.62, z, 90), box(0.006, 0.035, w * 0.7, DARK, x=x + 0.022, z=z, y=y + 0.05)]


def cinema_a():
    body, side, gold = "#6b4f8f", "#e9e6f2", "#ffd66b"
    cx, cz, w, d, h = -0.16, -0.3, 1.45, 1.05, 0.92
    x1, z1 = cx + w / 2, cz + d / 2
    p = [plate(2, PLAZA),
         box(w + 0.05, 0.1, d + 0.05, ROOF, x=cx, z=cz), box(w, h, d, body, x=cx, z=cz, y=0.1),
         box(w + 0.06, 0.07, d + 0.06, ROOF, x=cx, z=cz, y=0.1 + h),
         # auditorium box at the back
         box(0.8, 0.2, 0.5, "#57407a", x=cx - 0.24, z=cz - 0.22, y=1.09), box(0.85, 0.04, 0.55, ROOF, x=cx - 0.24, z=cz - 0.22, y=1.29),
         box(0.22, 0.1, 0.2, "#9a9aa8", x=cx + 0.45, z=cz - 0.25, y=1.09), box(0.14, 0.07, 0.14, "#b8b8c4", x=cx + 0.45, z=cz + 0.05, y=1.09)]
    # entrance: glass doors + deep canopy with a lit edge
    ex = cx
    p += [box(0.56, 0.36, 0.016, GLASS2, x=ex, z=z1 + 0.008, y=0.04),
          *[box(0.018, 0.36, 0.01, WHITE, x=ex + dx, z=z1 + 0.02, y=0.04) for dx in (-0.27, -0.09, 0.09, 0.27)],
          box(0.8, 0.09, 0.28, "#c0392f", x=ex, z=z1 + 0.14, y=0.53), box(0.84, 0.025, 0.31, gold, x=ex, z=z1 + 0.14, y=0.52),
          box(0.022, 0.5, 0.022, gold, x=ex - 0.37, z=z1 + 0.26, y=0.03), box(0.022, 0.5, 0.022, gold, x=ex + 0.37, z=z1 + 0.26, y=0.03)]
    p += [box(0.03, 0.03, 0.012, "#fff6c8", x=ex - 0.36 + i * 0.08, z=z1 + 0.286, y=0.56) for i in range(10)]
    p += [box(0.3, 0.006, 0.42, "#c0392f", x=ex, z=z1 + 0.24, y=0.03)]                       # red carpet
    p += [*poster_f(cx - 0.55, 0.14, z1, POSTERS[0]), *poster_f(cx + 0.55, 0.14, z1, POSTERS[2])]
    for z, col in zip((cz + 0.3, cz, cz - 0.3), (POSTERS[1], POSTERS[4], POSTERS[0])):
        p += poster_s(x1, 0.2, z, col, w=0.21, h=0.34)
    # film-strip band on both fronts
    p += [box(w - 0.1, 0.09, 0.012, DARK, x=cx, z=z1 + 0.006, y=0.76), box(0.012, 0.09, d - 0.1, DARK, x=x1 + 0.006, z=cz, y=0.76)]
    p += [box(0.05, 0.045, 0.006, WHITE, x=cx - 0.6 + i * 0.1, z=z1 + 0.014, y=0.783) for i in range(13)]
    p += [box(0.006, 0.045, 0.05, WHITE, x=x1 + 0.014, z=cz - 0.4 + i * 0.1, y=0.783) for i in range(9)]
    # sign support on the roof edge
    p += [box(0.03, 0.16, 0.03, DARK, x=ex - 0.2, z=z1 - 0.05, y=1.09), box(0.03, 0.16, 0.03, DARK, x=ex + 0.2, z=z1 - 0.05, y=1.09),
          box(0.72, 0.04, 0.05, gold, x=ex, z=z1 - 0.05, y=1.18), box(0.72, 0.04, 0.05, gold, x=ex, z=z1 - 0.05, y=1.38),
          box(0.72, 0.2, 0.03, "#c0392f", x=ex, z=z1 - 0.06, y=1.2)]
    p += [tree(0.82, 0.82), part(SUB + "planter", x=-0.78, z=0.82, y=0.03), *lamp(0.84, 0.35), bench(0.45, 0.86)]
    cand("cand-cinema-a", "Kino", "Cinema", "Kino", "cinema A – modern", p,
         [sg("KINO", "CINEMA", "KINO", "#c0392f", [ex, 1.3, z1 - 0.02], width=0.66)])


def cinema_b():
    cream, red, gold, teal = "#f3dfae", "#b8443c", "#ffd66b", "#2f7f7a"
    cx, cz, w, d = -0.15, -0.3, 1.3, 1.0
    x1, z1 = cx + w / 2, cz + d / 2
    p = [plate(2, PLAZA),
         box(w + 0.05, 0.1, d + 0.05, teal, x=cx, z=cz), box(w, 0.8, d, cream, x=cx, z=cz, y=0.1),
         box(w + 0.05, 0.05, d + 0.05, red, x=cx, z=cz, y=0.9),
         box(w - 0.12, 0.05, d - 0.12, ROOF, x=cx, z=cz, y=0.95),
         # stepped facade
         box(1.0, 0.24, 0.12, cream, x=cx, z=z1 - 0.06, y=0.95), box(1.04, 0.045, 0.16, red, x=cx, z=z1 - 0.06, y=1.19),
         box(0.64, 0.22, 0.12, cream, x=cx, z=z1 - 0.06, y=1.235), box(0.68, 0.045, 0.16, red, x=cx, z=z1 - 0.06, y=1.455),
         box(0.3, 0.18, 0.12, cream, x=cx, z=z1 - 0.06, y=1.5), box(0.34, 0.045, 0.16, red, x=cx, z=z1 - 0.06, y=1.68),
         disc(0.13, teal, cx, 1.34, z1 + 0.008), disc(0.09, gold, cx, 1.34, z1 + 0.018), disc(0.03, teal, cx, 1.34, z1 + 0.028)]
    p += [box(0.05, 0.7, 0.025, red, x=cx + dx, z=z1 + 0.012, y=0.2) for dx in (-0.62, 0.62)]
    # tall windows above the marquee
    p += [arch(0.13, 0.3, teal, cx + dx, 0.56, z1 + 0.012) for dx in (-0.3, -0.1, 0.1, 0.3)]
    # marquee with bulbs
    p += [box(0.98, 0.11, 0.24, red, x=cx, z=z1 + 0.12, y=0.42), box(1.0, 0.022, 0.26, gold, x=cx, z=z1 + 0.12, y=0.53),
          box(0.9, 0.045, 0.01, "#fff3d6", x=cx, z=z1 + 0.245, y=0.452)]
    p += [box(0.035, 0.035, 0.012, "#fff6c8", x=cx - 0.45 + i * 0.09, z=z1 + 0.248, y=0.425) for i in range(11)]
    # doors, ticket booth, posters
    p += [arch(0.2, 0.36, teal, cx - 0.23, 0.04, z1 + 0.012), arch(0.2, 0.36, teal, cx + 0.23, 0.04, z1 + 0.012),
          disc(0.035, GLASS2, cx - 0.23, 0.29, z1 + 0.028), disc(0.035, GLASS2, cx + 0.23, 0.29, z1 + 0.028),
          box(0.17, 0.27, 0.12, gold, x=cx, z=z1 + 0.07, y=0.03), box(0.12, 0.09, 0.01, DARK, x=cx, z=z1 + 0.133, y=0.17),
          box(0.2, 0.035, 0.15, red, x=cx, z=z1 + 0.07, y=0.3),
          *poster_f(cx - 0.49, 0.13, z1, POSTERS[3], w=0.17, h=0.24), *poster_f(cx + 0.49, 0.13, z1, POSTERS[4], w=0.17, h=0.24)]
    for z, col in zip((cz + 0.24, cz - 0.02, cz - 0.28), (POSTERS[0], POSTERS[2], POSTERS[1])):
        p += poster_s(x1, 0.16, z, col, w=0.18, h=0.26)
    p += [arch(0.14, 0.28, teal, x1 + 0.008, 0.54, z, 90) for z in (cz - 0.28, cz - 0.02, cz + 0.24)]
    # vertical sign fin at the front-right corner, one letter per board
    fx, fz = x1 + 0.03, z1 + 0.03
    p += [box(0.24, 1.14, 0.07, teal, x=fx, z=fz, y=0.6), box(0.27, 0.035, 0.09, gold, x=fx, z=fz, y=1.74),
          box(0.035, 0.1, 0.035, gold, x=fx, z=fz, y=1.775), ball(0.045, "#fff6c8", fx, fz, 1.87)]
    letters = {"sk": ["★", "K", "I", "N", "O", "★"], "en": list("CINEMA"), "cs": ["★", "K", "I", "N", "O", "★"]}
    signs = [sg(letters["sk"][i], letters["en"][i], letters["cs"][i], red, [fx, 1.64 - i * 0.175, fz + 0.045], width=0.19)
             for i in range(6)]
    p += [tree(0.82, 0.75), *lamp(-0.82, 0.72), part(SUB + "planter", x=0.45, z=0.84, y=0.03), tree(-0.84, -0.84, False)]
    cand("cand-cinema-b", "Kino", "Cinema", "Kino", "cinema B – old picture house", p, signs)


# ───────────────────────── post office ─────────────────────────
def postbox(x, z, y=0.03):
    ye = "#f6c22d"
    arc = [(0.085 * math.cos(math.pi * i / 8), 0.06 * math.sin(math.pi * i / 8)) for i in range(9)]
    return [box(0.05, 0.06, 0.05, DARK, x=x, z=z, y=y), box(0.17, 0.2, 0.12, ye, x=x, z=z, y=y + 0.06),
            extrude(arc, 0.12, ye, x, y + 0.26, z), box(0.11, 0.022, 0.006, DARK, x=x, z=z + 0.063, y=y + 0.21),
            box(0.07, 0.045, 0.006, WHITE, x=x, z=z + 0.063, y=y + 0.12)]


def envelope(x, y, z, w=0.34, h=0.23):
    """An envelope emblem on a wall facing +z, bottom centre (x, y)."""
    t = 0.022
    flap = lambda a, b: extrude([(a[0], a[1] - t / 2), (b[0], b[1] - t / 2), (b[0], b[1] + t / 2), (a[0], a[1] + t / 2)], 0.006, "#24548c", x, y, z + 0.02)
    return [box(w + 0.04, h + 0.04, 0.012, "#24548c", x=x, z=z + 0.006, y=y - 0.02), box(w, h, 0.012, WHITE, x=x, z=z + 0.012, y=y),
            flap((-w / 2, h - 0.012), (0, h * 0.42)), flap((0, h * 0.42), (w / 2, h - 0.012))]


def post_a():
    yellow, wall = "#f6c22d", "#f1eee4"
    cx, cz, w, d = -0.2, -0.38, 1.35, 0.95
    x1, z1 = cx + w / 2, cz + d / 2
    p = [plate(2, PLAZA), box(1.96, 0.012, 0.56, ASPH, z=0.69, y=0.03),
         box(w + 0.05, 0.09, d + 0.05, TRIM, x=cx, z=cz), box(w, 0.78, d, wall, x=cx, z=cz, y=0.09),
         box(w + 0.02, 0.11, d + 0.02, yellow, x=cx, z=cz, y=0.54),
         box(w + 0.09, 0.09, d + 0.09, yellow, x=cx, z=cz, y=0.87), box(w - 0.04, 0.04, d - 0.04, ROOF, x=cx, z=cz, y=0.96),
         # raised entrance bay with the envelope
         box(0.56, 1.14, 0.12, wall, x=cx - 0.12, z=z1 - 0.01, y=0.03), box(0.64, 0.08, 0.2, yellow, x=cx - 0.12, z=z1 - 0.01, y=1.17),
         *envelope(cx - 0.12, 0.81, z1 + 0.05),
         box(0.34, 0.38, 0.016, GLASS2, x=cx - 0.12, z=z1 + 0.058, y=0.05), box(0.018, 0.38, 0.01, "#24548c", x=cx - 0.12, z=z1 + 0.07, y=0.05),
         box(0.56, 0.05, 0.2, yellow, x=cx - 0.12, z=z1 + 0.14, y=0.48),
         # roof units
         box(0.34, 0.12, 0.26, "#9a9aa8", x=cx - 0.3, z=cz - 0.15, y=1.0), box(0.2, 0.08, 0.2, "#b8b8c4", x=cx + 0.3, z=cz - 0.2, y=1.0)]
    for x in (-0.55, 0.3, 0.52):
        p += [*win_f(cx + x - 0.02, 0.17, z1, 0.18, 0.26, frame=yellow), *win_f(cx + x - 0.02, 0.68, z1, 0.18, 0.13)]
    for z in (cz - 0.28, cz, cz + 0.28):
        p += [*win_s(x1, 0.17, z, 0.18, 0.26, frame=yellow), *win_s(x1, 0.68, z, 0.18, 0.13)]
    p += [yellow_van(0.42, 0.66, 90), *postbox(-0.58, 0.34), tree(-0.86, 0.24), part(SUB + "planter", x=0.8, z=0.3, y=0.03),
          *lamp(-0.86, 0.86), yellow_van(0.73, -0.6)]
    cand("cand-post-a", "Pošta", "Post office", "Pošta", "post office A – new, white and yellow", p,
         [sg("POŠTA", "POST OFFICE", "POŠTA", "#24548c", [x1 + 0.045, 0.555, cz], rot=90)])


def post_b():
    ochre, cream, red, stone = "#e6ad55", "#f6ead0", "#a9483d", "#9f9aab"
    cx, cz, w, d, h = -0.18, -0.36, 1.3, 0.82, 0.76
    x1, z1 = cx + w / 2, cz + d / 2
    p = [plate(2, PLAZA),
         box(w + 0.05, 0.12, d + 0.05, stone, x=cx, z=cz), box(w, h, d, ochre, x=cx, z=cz, y=0.12),
         box(w + 0.04, 0.05, d + 0.04, cream, x=cx, z=cz, y=0.49), box(w + 0.05, 0.06, d + 0.05, cream, x=cx, z=cz, y=0.86),
         *gable(d, 0.46, w, red, ochre, x=cx, z=cz, y=0.92, rot=90),
         # central front gable with a clock
         box(0.5, 0.92, 0.1, ochre, x=cx, z=z1 + 0.0101, y=0.03),      # 0.0001 proud of the eave: no z-fight
         box(0.56, 0.05, 0.12, cream, x=cx, z=z1 + 0.012, y=0.92),
         *gable(0.52, 0.34, 0.34, red, ochre, x=cx, z=z1 - 0.1, y=0.96),
         *clock(cx, 1.05, z1 + 0.07, 0, 0.085),
         box(0.11, 0.3, 0.11, "#b96f52", x=cx - 0.44, z=cz - 0.1, y=1.08), box(0.14, 0.035, 0.14, ROOF, x=cx - 0.44, z=cz - 0.1, y=1.38),
         box(0.11, 0.3, 0.11, "#b96f52", x=cx + 0.42, z=cz - 0.1, y=1.08), box(0.14, 0.035, 0.14, ROOF, x=cx + 0.42, z=cz - 0.1, y=1.38),
         arch(0.3, 0.44, cream, cx, 0.03, z1 + 0.068), arch(0.22, 0.39, "#6b4a35", cx, 0.03, z1 + 0.08),
         box(0.34, 0.04, 0.12, stone, x=cx, z=z1 + 0.12, y=0.03)]
    for x in (-0.48, 0.48):
        p += [arch(0.19, 0.29, cream, cx + x, 0.16, z1 + 0.008), arch(0.13, 0.25, "#5d86b8", cx + x, 0.17, z1 + 0.018),
              *win_f(cx + x, 0.6, z1, 0.13, 0.18, frame=cream)]
    for z in (cz - 0.2, cz + 0.2):
        p += [arch(0.19, 0.29, cream, x1 + 0.008, 0.16, z, 90), arch(0.13, 0.25, "#5d86b8", x1 + 0.018, 0.17, z, 90),
              *win_s(x1, 0.6, z, 0.13, 0.18, frame=cream)]
    p += [disc(0.085, cream, x1 + 0.02, 1.1, cz, 90), disc(0.06, "#5d86b8", x1 + 0.032, 1.1, cz, 90),
          *postbox(-0.6, 0.45), yellow_van(0.32, 0.66, 90), tree(0.8, -0.55), tree(0.82, 0.0, False),
          *lamp(0.84, 0.55), bench(-0.55, 0.84), box(0.34, 0.012, 0.62, "#c4bfd2", x=cx, z=0.48, y=0.03)]
    cand("cand-post-b", "Pošta", "Post office", "Pošta", "post office B – old, pitched roof", p,
         [sg("POŠTA", "POST OFFICE", "POŠTA", "#f6c22d", [cx, 0.66, z1 + 0.085], text_color="#1d2340")])


# ───────────────────────── hotel ─────────────────────────
def hotel_a():
    wall, accent, rail = "#f0dfc8", "#8c3f52", "#4a4a5e"
    cx, cz, w, d = -0.24, -0.34, 1.08, 0.9
    x1, z1 = cx + w / 2, cz + d / 2
    ground, fh, floors = 0.46, 0.27, 6
    top = 0.03 + ground + floors * fh
    p = [plate(2, PLAZA), box(1.96, 0.012, 0.42, ASPH, z=0.75, y=0.03),
         box(w + 0.08, ground, d + 0.08, accent, x=cx, z=cz, y=0.03),
         box(w, floors * fh, d, wall, x=cx, z=cz, y=0.03 + ground),
         box(w + 0.1, 0.05, d + 0.1002, "#e0b64a", x=cx, z=cz, y=0.03 + ground),      # 0.0001 proud: no z-fight
         box(w + 0.1, 0.08, d + 0.1, accent, x=cx, z=cz, y=top), box(w - 0.02, 0.03, d - 0.02, ROOF, x=cx, z=cz, y=top + 0.08),
         box(0.42, 0.22, 0.32, wall, x=cx - 0.24, z=cz - 0.2, y=top + 0.08), box(0.47, 0.04, 0.37, accent, x=cx - 0.24, z=cz - 0.2, y=top + 0.3),
         # middle risalit
         box(0.32, floors * fh, 0.05, accent, x=cx, z=z1 + 0.025, y=0.03 + ground)]
    for i in range(floors):
        y = 0.03 + ground + i * fh
        p += [*win_f(cx, y + 0.07, z1 + 0.05, 0.16, 0.15)]
        for x in (-0.34, 0.34):
            p += [box(0.15, 0.2, 0.014, GLASS, x=cx + x, z=z1 + 0.007, y=y + 0.05),
                  box(0.27, 0.025, 0.11, WHITE, x=cx + x, z=z1 + 0.055, y=y + 0.04),
                  box(0.27, 0.08, 0.012, rail, x=cx + x, z=z1 + 0.108, y=y + 0.055)]
        for z in (cz - 0.27, cz, cz + 0.27):
            p += win_s(x1, y + 0.07, z, 0.13, 0.15)
    # entrance
    p += [box(0.42, 0.34, 0.016, GLASS2, x=cx, z=z1 + 0.048, y=0.04), box(0.018, 0.34, 0.01, "#e0b64a", x=cx, z=z1 + 0.06, y=0.04),
          box(0.66, 0.05, 0.3, "#c0392f", x=cx, z=z1 + 0.18, y=0.43), box(0.68, 0.018, 0.32, "#e0b64a", x=cx, z=z1 + 0.18, y=0.42),
          box(0.022, 0.4, 0.022, "#e0b64a", x=cx - 0.3, z=z1 + 0.3, y=0.03), box(0.022, 0.4, 0.022, "#e0b64a", x=cx + 0.3, z=z1 + 0.3, y=0.03),
          box(0.26, 0.006, 0.36, "#c0392f", x=cx, z=z1 + 0.2, y=0.045)]
    p += [box(0.2, 0.22, 0.014, GLASS2, x=cx + s * 0.4, z=z1 + 0.047, y=0.11) for s in (-1, 1)]
    p += [box(0.014, 0.22, 0.2, GLASS2, x=x1 + 0.047, z=z, y=0.11) for z in (cz - 0.27, cz, cz + 0.27)]
    # roof sign frame
    p += [box(0.03, 0.14, 0.03, DARK, x=cx + s * 0.22, z=z1 - 0.04, y=top + 0.08) for s in (-1, 1)]
    p += [box(0.6, 0.2, 0.03, accent, x=cx + 0.0, z=z1 - 0.05, y=top + 0.2), box(0.64, 0.025, 0.05, "#e0b64a", x=cx, z=z1 - 0.045, y=top + 0.4)]
    p += [car("taxi", 0.36, 0.74, 90), part(SUB + "planter", x=-0.76, z=0.34, y=0.03), part(SUB + "planter", x=0.34, z=0.34, y=0.03),
          tree(0.8, 0.22), tree(0.8, -0.3), tree(0.8, -0.82, False), *lamp(-0.86, 0.86), *lamp(0.88, 0.48)]
    cand("cand-hotel-a", "Hotel", "Hotel", "Hotel", "hotel A – city tower", p,
         [sg("HOTEL", "HOTEL", "HOTEL", "#c0392f", [cx, top + 0.3, z1 - 0.01], width=0.52)])


def hotel_b():
    wall, wood, coral, water = "#f7f1e6", "#b98457", "#e8775a", "#57c4e5"
    p = [plate(2, PLAZA)]

    def wing(x0, x1, z0, z1, floors, front, side):
        cx, cz, w, d = (x0 + x1) / 2, (z0 + z1) / 2, x1 - x0, z1 - z0
        fh = 0.29
        out = [box(w, floors * fh + 0.04, d, wall, x=cx, z=cz, y=0.03),
               box(w + 0.04, 0.045, d + 0.04, wood, x=cx, z=cz, y=0.03 + floors * fh + 0.04)]
        for i in range(floors):
            y = 0.03 + i * fh
            for x in front:
                out += [box(0.22, 0.2, 0.014, GLASS, x=x, z=z1 + 0.007, y=y + 0.05),
                        box(0.012, 0.2, 0.008, WHITE, x=x, z=z1 + 0.018, y=y + 0.05)]
                if i:
                    out += [box(0.3, 0.025, 0.1, wood, x=x, z=z1 + 0.05, y=y + 0.03),
                            box(0.3, 0.075, 0.012, wood, x=x, z=z1 + 0.098, y=y + 0.045)]
            for z in side:
                out += [box(0.014, 0.2, 0.2, GLASS, x=x1 + 0.007, z=z, y=y + 0.05),
                        box(0.008, 0.2, 0.012, WHITE, x=x1 + 0.018, z=z, y=y + 0.05)]
        return out

    # back wing (3 floors) and a lower left wing with the roof terrace
    p += wing(-0.92, 0.86, -0.92, -0.36, 3, [0.02, 0.36, 0.68], [-0.64])
    p += wing(-0.92, -0.26, -0.36, 0.5, 2, [-0.74, -0.44], [-0.14, 0.26])
    top3, top2 = 0.03 + 3 * 0.29 + 0.085, 0.03 + 2 * 0.29 + 0.085
    p += [box(1.6, 0.03, 0.46, coral, x=-0.03, z=-0.66, y=top3),
          box(0.3, 0.12, 0.24, wall, x=-0.56, z=-0.68, y=top3 + 0.03), box(0.34, 0.03, 0.28, wood, x=-0.56, z=-0.68, y=top3 + 0.15),
          *[box(0.025, 0.16, 0.025, WHITE, x=x, z=z, y=top3 + 0.03) for x in (0.42, 0.74) for z in (-0.8, -0.52)],
          *[box(0.05, 0.022, 0.36, wood, x=0.42 + i * 0.08, z=-0.66, y=top3 + 0.19) for i in range(5)],
          box(0.6, 0.02, 0.82, wood, x=-0.59, z=0.07, y=top2),
          box(0.6, 0.075, 0.015, WHITE, x=-0.59, z=0.49, y=top2 + 0.02), box(0.015, 0.075, 0.82, WHITE, x=-0.29, z=0.07, y=top2 + 0.02),
          part("City Kit - Commercial/Models/OBJ format/detail-parasol-a", x=-0.6, z=-0.08, y=top2 + 0.02, scale=0.75),
          part("City Kit - Commercial/Models/OBJ format/detail-parasol-b", x=-0.55, z=0.27, y=top2 + 0.02, scale=0.75)]
    # entrance on the back wing
    p += [box(0.3, 0.27, 0.02, "#6b4a35", x=0.02, z=-0.35, y=0.03), box(0.46, 0.04, 0.22, coral, x=0.02, z=-0.26, y=0.32)]
    # pool with a deck, loungers
    p += [box(1.02, 0.03, 0.78, wood, x=0.36, z=0.45, y=0.03), box(0.74, 0.018, 0.5, WHITE, x=0.36, z=0.48, y=0.06),
          box(0.66, 0.012, 0.42, water, x=0.36, z=0.48, y=0.075),
          box(0.3, 0.004, 0.03, "#a8e4f5", x=0.28, z=0.4, y=0.088), box(0.22, 0.004, 0.03, "#a8e4f5", x=0.48, z=0.56, y=0.088)]
    for x in (0.02, 0.24):
        p += [box(0.11, 0.035, 0.22, coral, x=x, z=0.02 - 0.0, y=0.085),
              {**box(0.11, 0.03, 0.12, coral, x=x, z=-0.1, y=0.125), "pitch": 35}]
    p += [part("City Kit - Commercial/Models/OBJ format/detail-parasol-a", x=0.55, z=0.0, y=0.05, scale=0.9)]
    p += [tree(0.9, -0.18), part(SUB + "planter", x=-0.14, z=0.88, y=0.03),
          part(SUB + "planter", x=0.42, z=0.92, y=0.03), car("taxi", -0.62, 0.8, 90), *lamp(-0.16, 0.56)]
    # sign panel on the back wing roof
    p += [box(0.03, 0.12, 0.03, DARK, x=0.02 + s * 0.2, z=-0.42, y=top3) for s in (-1, 1)]
    p += [box(0.56, 0.2, 0.03, "#2f5d6b", x=0.02, z=-0.43, y=top3 + 0.09)]
    cand("cand-hotel-b", "Hotel", "Hotel", "Hotel", "hotel B – boutique with pool", p,
         [sg("HOTEL", "HOTEL", "HOTEL", "#2f5d6b", [0.02, top3 + 0.19, -0.395], width=0.52)])


# ───────────────────────── church ─────────────────────────
def church_a():
    wall, roof, stone, gl = "#f4efe2", "#b4533f", "#a9a4b4", "#44679c"
    p = [plate(2, LAWN)]
    # nave along x, tower at the -x end
    cx, cz, w, d, h = 0.14, -0.22, 0.98, 0.7, 0.66
    x1, z1 = cx + w / 2, cz + d / 2
    p += [box(w + 0.04, 0.1, d + 0.04, stone, x=cx, z=cz, y=0.03), box(w, h, d, wall, x=cx, z=cz, y=0.03),
          *gable(d, 0.48, w, roof, wall, x=cx, z=cz, y=0.03 + h, rot=90)]
    for x in (cx - 0.24, cx + 0.04, cx + 0.32):
        p += [arch(0.15, 0.4, stone, x, 0.18, z1 + 0.008), arch(0.1, 0.36, gl, x, 0.2, z1 + 0.018)]
    # apse / chancel on the +x end with a round window in the gable
    p += [box(0.28, 0.46, 0.44, wall, x=x1 + 0.14, z=cz, y=0.03), *gable(0.44, 0.28, 0.28, roof, wall, x=x1 + 0.14, z=cz, y=0.49, rot=90, over=0.04),
          arch(0.11, 0.3, stone, x1 + 0.288, 0.13, cz, 90), arch(0.07, 0.26, gl, x1 + 0.298, 0.15, cz, 90),
          disc(0.11, stone, x1 + 0.012, 0.9, cz, 90), disc(0.075, gl, x1 + 0.024, 0.9, cz, 90)]
    # tower
    tx, tz, tw = -0.55, -0.14, 0.48
    f = tz + tw / 2
    p += [box(tw + 0.05, 0.1, tw + 0.05, stone, x=tx, z=tz, y=0.03), box(tw, 1.46, tw, wall, x=tx, z=tz, y=0.03),
          box(tw + 0.05, 0.045, tw + 0.05, stone, x=tx, z=tz, y=0.86), box(tw + 0.07, 0.07, tw + 0.07, stone, x=tx, z=tz, y=1.47),
          pyramid(tw + 0.08, 0.78, roof, tx, 1.54, tz), ball(0.04, "#e0b64a", tx, tz, 2.28), *cross(tx, 2.34, tz),
          arch(0.24, 0.42, stone, tx, 0.03, f + 0.008), arch(0.17, 0.37, "#6b4a35", tx, 0.03, f + 0.018),
          box(0.01, 0.34, 0.006, DARK, x=tx, z=f + 0.03, y=0.04),
          *clock(tx, 0.66, f + 0.008, 0, 0.11),
          arch(0.13, 0.3, DARK, tx, 1.08, f + 0.008), arch(0.13, 0.3, DARK, tx + tw / 2 + 0.008, 1.08, tz, 90)]
    p += [box(0.11, 0.012, 0.028, stone, x=tx, z=f + 0.022, y=y) for y in (1.14, 1.21, 1.28)]
    p += [box(0.028, 0.012, 0.11, stone, x=tx + tw / 2 + 0.022, z=tz, y=y) for y in (1.14, 1.21, 1.28)]
    # path, fence, trees, flowers
    p += [box(0.24, 0.012, 0.86, "#d9ceb4", x=tx, z=0.53, y=0.03), box(1.0, 0.012, 0.18, "#d9ceb4", x=-0.17, z=0.42, y=0.028)]
    for x in (-0.9, -0.76, 0.02, 0.16, 0.3, 0.44, 0.58, 0.72, 0.86):
        p.append(box(0.035, 0.13, 0.035, "#f5f3ee", x=x if x > -0.3 else x, z=0.92, y=0.03))
    p += [box(0.19, 0.025, 0.018, "#f5f3ee", x=-0.83, z=0.92, y=0.11), box(0.87, 0.025, 0.018, "#f5f3ee", x=0.44, z=0.92, y=0.11)]
    p += [tree(0.82, 0.62), tree(0.55, 0.7, False), tree(-0.86, -0.72), tree(-0.55, -0.82, False), tree(0.86, -0.72),
          tree(-0.86, 0.5, False), bench(0.12, 0.66)]
    p += [part("Nature Kit/Models/OBJ format/" + n, x=x, z=z, y=0.03, scale=0.42) for n, x, z in
          (("flower_redA", -0.3, 0.6), ("flower_yellowA", -0.2, 0.68), ("flower_purpleA", -0.3, 0.76), ("flower_redA", -0.8, 0.62),
           ("flower_yellowA", -0.8, 0.74), ("flower_purpleA", 0.3, 0.62), ("flower_redA", 0.4, 0.7))]
    cand("cand-church-a", "Kostol", "Church", "Kostel", "church A – village church", p)


def church_b():
    stone, stone2, roof, gl, trim = "#c9c3cf", "#a59fb2", "#55607e", "#3f5f94", "#ece8f1"
    p = [plate(2, PLAZA)]
    cx, z0, z1, w, h = -0.14, -0.78, 0.26, 0.74, 0.7
    cz, d = (z0 + z1) / 2, z1 - z0
    p += [box(w + 0.04, 0.12, d + 0.04, stone2, x=cx, z=cz, y=0.03), box(w, h, d, stone, x=cx, z=cz, y=0.03),
          *gable(w, 0.46, d, roof, stone, x=cx, z=cz, y=0.03 + h, over=0.04)]
    # side windows and buttresses (+x)
    for z in (-0.58, -0.28, 0.02):
        p += [arch(0.15, 0.38, trim, cx + w / 2 + 0.008, 0.2, z, 90), arch(0.09, 0.33, gl, cx + w / 2 + 0.018, 0.22, z, 90)]
    for z in (-0.73, -0.43, -0.13, 0.17):
        p += [box(0.08, 0.46, 0.07, stone2, x=cx + w / 2 + 0.04, z=z, y=0.03),
              extrude([(0, 0), (0.08, 0), (0, 0.11)], 0.07, stone2, cx + w / 2, 0.49, z)]
    # round apse on the +x side of the nave end (transept chapel)
    ax, az = cx + w / 2 + 0.13, -0.66
    p += [cyl(0.25, 0.5, stone, ax, az, 0.03), cyl(0.28, 0.045, trim, ax, az, 0.53), cyl(0.29, 0.24, roof, ax, az, 0.575, top=0.0),
          arch(0.08, 0.24, gl, ax + 0.248, 0.18, az, 90)]
    # two front towers
    tw, f = 0.34, z1 + 0.1
    for s in (-1, 1):
        tx = cx + s * 0.42
        tz = f - tw / 2
        p += [box(tw + 0.04, 0.12, tw + 0.04, stone2, x=tx, z=tz, y=0.03), box(tw, 1.3, tw, stone, x=tx, z=tz, y=0.03),
              box(tw + 0.04, 0.04, tw + 0.04, trim, x=tx, z=tz, y=0.8), box(tw + 0.06, 0.06, tw + 0.06, trim, x=tx, z=tz, y=1.32),
              pyramid(tw + 0.05, 0.56, roof, tx, 1.38, tz), ball(0.03, "#e0b64a", tx, tz, 1.91), *cross(tx, 1.96, tz, s=0.75),
              arch(0.1, 0.24, DARK, tx, 1.0, f + 0.008), arch(0.07, 0.2, gl, tx, 0.42, f + 0.008)]
        if s == 1:
            p += [arch(0.1, 0.24, DARK, tx + tw / 2 + 0.008, 1.0, tz, 90), arch(0.07, 0.2, gl, tx + tw / 2 + 0.008, 0.42, tz, 90)]
    # front: portal, rose window, steps, cross on the gable
    p += [arch(0.34, 0.5, trim, cx, 0.09, z1 + 0.012), arch(0.26, 0.45, stone2, cx, 0.09, z1 + 0.022),
          arch(0.2, 0.41, "#6b4a35", cx, 0.09, z1 + 0.032), box(0.01, 0.36, 0.006, DARK, x=cx, z=z1 + 0.045, y=0.1),
          disc(0.14, trim, cx, 0.77, z1 + 0.035), disc(0.105, gl, cx, 0.77, z1 + 0.046),
          box(0.2, 0.014, 0.008, trim, x=cx, z=z1 + 0.058, y=0.763), box(0.014, 0.2, 0.008, trim, x=cx, z=z1 + 0.058, y=0.67),
          *cross(cx, 1.21, z1 + 0.01, s=0.8),
          box(0.56, 0.035, 0.2, trim, x=cx, z=z1 + 0.12, y=0.03), box(0.46, 0.03, 0.12, trim, x=cx, z=z1 + 0.08, y=0.065)]
    # garden
    p += [box(0.34, 0.012, 0.5, "#c4bfd2", x=cx, z=0.72, y=0.03),
          box(0.5, 0.014, 0.62, LAWN, x=-0.66, z=0.66, y=0.03), box(0.66, 0.014, 1.0, LAWN, x=0.6, z=0.45, y=0.03),
          tree(-0.78, 0.62), tree(-0.55, 0.86, False), tree(0.8, 0.28), tree(0.8, 0.7), tree(0.82, -0.2, False),
          tree(-0.82, -0.2, False), bench(0.38, 0.66), *lamp(0.14, 0.82)]
    for x0, x1 in ((-0.92, -0.34), (0.06, 0.92)):                     # low stone wall with a gap for the path
        p += [box(x1 - x0, 0.1, 0.06, stone2, x=(x0 + x1) / 2, z=0.94, y=0.03), box(x1 - x0 + 0.02, 0.025, 0.08, trim, x=(x0 + x1) / 2, z=0.94, y=0.13)]
        p += [box(0.09, 0.2, 0.09, stone2, x=x, z=0.94, y=0.03) for x in (x0, x1)] + [box(0.11, 0.03, 0.11, trim, x=x, z=0.94, y=0.23) for x in (x0, x1)]
    cand("cand-church-b", "Kostol", "Church", "Kostel", "church B – stone chapel, two towers", p)


def recipes():
    """The ten recipes. Built on call, not on import: they write their generated solids under OUT."""
    C.clear()
    for fn in (station_a, station_b, cinema_a, cinema_b, post_a, post_b, hotel_a, hotel_b, church_a, church_b):
        fn()
    return C


# ───────────────────────── render + sheet ─────────────────────────
SCALE = [("assets/sprites/L1/l1-house-a-0.png", "house (L1, 1×1)"), ("assets/sprites/L3/l3-police.png", "police (L3)"),
         ("assets/sprites/L3/l3-townhall.png", "town hall (L3)"), ("assets/sprites/L4/l4-sky-a-0.png", "skyscraper (L4)")]


def sheet():
    cat = {e["id"]: e for e in json.load(open(f"{OUT}/catalog.json"))}
    try:
        font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 18)
        big = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Bold.ttf", 26)
    except OSError:
        font = big = ImageFont.load_default()

    def row(title, items):
        ims = [(Image.open(path).convert("RGBA"), text) for path, text in items]
        return title, ims, max(i.height for i, _ in ims), sum(i.width + 30 for i, _ in ims) + 30

    have = [r for r in C if r["id"] in cat]
    groups = (("Station", "station"), ("Cinema + Post office", ("cinema", "post")), ("Hotel + Church", ("hotel", "church")))
    rows = [row(t, [(f"{OUT}/{cat[r['id']]['file']}", r["label"]) for r in have
                    if r["id"].split("-")[1] in ((k,) if isinstance(k, str) else k)]) for t, k in groups]
    rows.append(row("SCALE – shipped buildings at the same pixel scale", SCALE))
    img = Image.new("RGBA", (max(r[3] for r in rows), sum(r[2] + 90 for r in rows) + 20), (236, 240, 232, 255))
    d = ImageDraw.Draw(img)
    y = 10
    for title, ims, h, _ in rows:
        d.text((20, y), title, fill=(30, 30, 30), font=big)
        y += 45
        x = 30
        for im, text in ims:
            img.alpha_composite(im, (x, y + h - im.height))
            d.text((x, y + h + 6), text, fill=(40, 40, 40), font=font)
            x += im.width + 30
        y += h + 45
    img.convert("RGB").save(f"{OUT}/sheet.png")
    print(f"{OUT}/sheet.png", img.size)


def main():
    args = sys.argv[1:]
    os.makedirs(OUT, exist_ok=True)
    recipes()
    json.dump(C, open(f"{OUT}/recipes.json", "w"), indent=1, ensure_ascii=False)
    print(f"{OUT}/recipes.json", len(C), "recipes")
    if "--no-render" not in args:
        only = [args[args.index("--only") + 1]] if "--only" in args else []
        cmd = ["swift", "tools/render/render_sprites.swift", f"{OUT}/recipes.json", OUT] + only
        env = {**os.environ, "DEVELOPER_DIR": "/Applications/Xcode.app/Contents/Developer"}
        subprocess.run(cmd, check=True, env=env)
    sheet()


if __name__ == "__main__":
    main()
