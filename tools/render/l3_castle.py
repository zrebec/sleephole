#!/usr/bin/env python3
"""Candidate render of a new level-3 building: a castle on a rock ("Hrad"), 4×4.

NOT part of recipes.json – nothing is installed into assets/sprites.

    build/l3-candidates/castle/recipes.json   the recipe (cand-castle)
    build/l3-candidates/castle/obj/           generated rock / roof solids + recoloured Castle Kit pieces
    build/l3-candidates/castle/L3/            the rendered sprite (+ catalog.json)

Usage (repo root; the renderer needs the Bash sandbox DISABLED – inside it ModelIO silently loads empty models):

    python3 tools/render/l3_castle.py               # recipe + render
    python3 tools/render/l3_castle.py --no-render   # recipe only
"""
import json
import math
import os
import random
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import l3_civic as civ                                                  # noqa: E402
from make_recipes import part, box, HOL, SUB, NAT                       # noqa: E402
from PIL import Image                                                   # noqa: E402

OUT = "build/l3-candidates/castle"
civ.OUT = OUT                       # its generated solids go under our folder
CK = "Castle Kit/Models/OBJ format/"
KENNEY = "assets/Kenney Game Assets All-in-1 3/3D assets/"

STONE, STONE_D, STONE_L = "#c9bfb1", "#a89d92", "#ded5c6"
ROOF, ROOF_D = "#278590", "#1c5f70"           # the one strong colour: deep blue-green
WOOD, GOLD, DARK = "#8a5f42", "#efbe45", "#3a3440"
ROCKS = ("#a89a8b", "#b8ab9a", "#988a80", "#b0a08e")
GRASS_TOPS = ("#86c86a", "#7cc26a")


# ───────────────────────── Castle Kit, recoloured ─────────────────────────
def colormap(flag=False):
    """Kenney's palette atlas with warm grey stone and blue-green roofs (16 columns, rows of 128 px)."""
    im = Image.open(KENNEY + CK + "Textures/colormap.png").convert("RGBA")
    px = im.load()

    def paint(col, row, top, bottom):
        for y in range(row * 128, row * 128 + 128):
            t = (y - row * 128) / 127
            c = tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)) + (255,)
            for x in range(col * 32, col * 32 + 32):
                px[x, y] = c

    for col, row, top, bottom in (
            (12, 3, (190, 178, 163), (190, 178, 163)), (13, 3, (192, 180, 165), (150, 138, 128)),   # stone
            (14, 3, (232, 224, 209), (232, 224, 209)), (15, 3, (234, 226, 212), (204, 192, 176)),   # light stone
            (8, 3, (150, 104, 74), (150, 104, 74)), (9, 3, (156, 108, 76), (120, 80, 60)),          # wood
            (8, 2, (48, 146, 152), (48, 146, 152)), (9, 2, (52, 152, 156), (27, 84, 104)),          # roofs
            (2, 3, (143, 131, 123), (143, 131, 123)), (3, 3, (147, 135, 127), (112, 101, 98))):     # rocks
        paint(col, row, top, bottom)
    if flag:                        # plain golden pennants (deliberately no national colours)
        paint(8, 2, (245, 196, 70), (245, 196, 70))
        paint(9, 2, (250, 204, 80), (226, 158, 48))
    return im


def ck(name, x, z, y=0.0, rot=0, s=0.42, flag=False):
    d = f"{OUT}/obj/{'ckflag' if flag else 'ck'}"
    os.makedirs(d + "/Textures", exist_ok=True)
    for ext in (".obj", ".mtl"):
        shutil.copyfile(KENNEY + CK + name + ext, f"{d}/{name}{ext}")
    colormap(flag).save(d + "/Textures/colormap.png")
    return {"src": f"@{d}/{name}", "pos": [round(x, 3), round(y, 3), round(z, 3)], "rot": rot, "scale": s}


HEIGHT = {"tower-square-base": 1.01, "tower-square-base-border": 0.45, "tower-square-mid": 1.01,
          "tower-square-mid-windows": 1.01, "tower-square-mid-color": 0.20, "tower-square-top-roof": 1.0,
          "tower-square-top-roof-high": 1.35, "tower-square-top-roof-high-windows": 1.08,
          "tower-hexagon-base": 1.31, "tower-hexagon-mid": 0.46, "tower-hexagon-roof": 0.83,
          "tower-hexagon-roof-secondary": 0.75, "tower-base": 1.31}


def stack(names, x, z, y, s):
    """Castle Kit pieces on top of each other; returns (parts, top y)."""
    out = []
    for n in names:
        out.append(ck(n, x, z, y, s=s))
        y += HEIGHT[n] * s - 0.004
    return out, y


def pennant(x, z, y, s=0.42, rot=90):
    return ck("flag-pennant", x, z, y, rot=rot, s=s, flag=True)


# ───────────────────────── rock ─────────────────────────
def mesh(faces):
    """Flat-shaded triangles [(3 points, colour)] → OBJ + MTL (several materials); returns the recipe part."""
    OUT_OBJ = f"{OUT}/obj"
    os.makedirs(OUT_OBJ, exist_ok=True)
    mesh.n += 1
    name = f"rock{mesh.n}"
    cols = sorted({c for _, c in faces})
    with open(f"{OUT_OBJ}/{name}.mtl", "w") as m:
        for i, c in enumerate(cols):
            rgb = [int(c[k:k + 2], 16) / 255 for k in (1, 3, 5)]
            m.write("newmtl m%d\nKd %.4f %.4f %.4f\n" % (i, *rgb))
    lines, n = [f"mtllib {name}.mtl"], 0
    for i, c in enumerate(cols):
        lines += [f"g g{i}", f"usemtl m{i}"]
        for tri, col in faces:
            if col != c:
                continue
            a, b, d = tri
            u, v = [b[k] - a[k] for k in range(3)], [d[k] - a[k] for k in range(3)]
            nn = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
            ln = math.sqrt(sum(q * q for q in nn)) or 1
            lines += ["v %.4f %.4f %.4f" % tuple(p) for p in tri]
            lines.append("vn %.4f %.4f %.4f" % tuple(q / ln for q in nn))
            vn = n // 3 + 1
            lines.append(f"f {n + 1}//{vn} {n + 2}//{vn} {n + 3}//{vn}")
            n += 3
    with open(f"{OUT_OBJ}/{name}.obj", "w") as o:
        o.write("\n".join(lines) + "\n")
    return {"src": f"@{OUT_OBJ}/{name}", "pos": [0, 0, 0]}


mesh.n = 0


def crag(poly, y0, y1, flare, seed, top=GRASS_TOPS[0], step=0.24):
    """A faceted rock with a flat top: `poly` is the top outline (x, z), counter-clockwise seen from above
    (+x east, +z south), star-shaped around its middle; the foot flares out by `flare`."""
    rnd = random.Random(seed)
    ring = []
    for (ax, az), (bx, bz) in zip(poly, poly[1:] + poly[:1]):
        k = max(1, round(math.hypot(bx - ax, bz - az) / step))
        ring += [(ax + (bx - ax) * i / k, az + (bz - az) * i / k) for i in range(k)]
    cx = sum(p[0] for p in ring) / len(ring)
    cz = sum(p[1] for p in ring) / len(ring)

    def push(p, d, jy, y):
        dx, dz = p[0] - cx, p[1] - cz
        ln = math.hypot(dx, dz) or 1
        clamp = lambda v: max(-1.95, min(1.95, v))
        return [clamp(p[0] + dx / ln * d), y + jy, clamp(p[1] + dz / ln * d)]

    upper = [push(p, rnd.uniform(-0.025, 0.025), 0, y1) for p in ring]
    middle = [push(p, flare * rnd.uniform(0.25, 1.0), rnd.uniform(-0.12, 0.12) * (y1 - y0), y0 + (y1 - y0) * 0.5) for p in ring]
    lower = [push(p, flare * rnd.uniform(0.7, 1.5), 0, y0) for p in ring]
    faces = []
    n = len(ring)
    for hi, lo in ((upper, middle), (middle, lower)):
        for i in range(n):
            j = (i + 1) % n
            a, b, c, d = hi[i], hi[j], lo[j], lo[i]
            for tri in (((a, b, c), (a, c, d)) if rnd.random() < 0.5 else ((a, b, d), (b, c, d))):
                faces.append((tri, rnd.choice(ROCKS)))
    mid = [cx, y1, cz]
    for i in range(n):
        faces.append(((mid, upper[(i + 1) % n], upper[i]), top))
    # make every side face point outwards (the winding depends on the outline's direction)
    out = []
    for tri, col in faces:
        a, b, c = tri
        u, v = [b[k] - a[k] for k in range(3)], [c[k] - a[k] for k in range(3)]
        nx, ny, nz = u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]
        mx, mz = (a[0] + b[0] + c[0]) / 3 - cx, (a[2] + b[2] + c[2]) / 3 - cz
        flip = ny < 0 if col == top else nx * mx + nz * mz < 0
        out.append(((a, c, b) if flip else (a, b, c), col))
    return mesh(out)


# ───────────────────────── small things ─────────────────────────
def cyl(r, h, color, x, z, y, seg=8, top=None):
    return civ.cyl(r, h, color, x=x, z=z, y=y, seg=seg, top=top)


def slit(x, y, z, side=False, w=0.045, h=0.1):
    return civ.arch(w, h, DARK, x, y, z, 90 if side else 0, t=0.012)


def house(x, z, y, w, d, h, rise, wall, roof, rot=0, windows=True):
    """A gabled house; rot 0 = ridge along z (gable faces +z), rot 90 = ridge along x."""
    wx, wz = (w, d) if rot == 0 else (d, w)
    p = [box(wx, h, wz, wall, x=x, z=z, y=y), *civ.gable(w, rise, d, roof, wall, x=x, y=y + h, z=z, rot=rot, over=0.035, th=0.035)]
    if windows:
        for i in (-1, 1):
            p += [slit(x + i * wx * 0.24, y + h * 0.42, z + wz / 2 + 0.004, h=h * 0.34),
                  slit(x + wx / 2 + 0.004, y + h * 0.42, z + i * wz * 0.24, side=True, h=h * 0.34)]
    return p


def pine(x, z, y=0.03, s=0.42):
    return part(CK + "tree-large", x=x, z=z, y=y, scale=s)


def leaf(x, z, y=0.03, s=0.8):
    return part(SUB + "tree-large", x=x, z=z, y=y, scale=s)


def bush(x, z, y=0.03, s=0.6):
    k = s * 0.14
    return [civ.ball(k, "#3f9e6e", x, z, y - k * 0.45), civ.ball(k * 0.75, "#52b57c", x + k, z + k * 0.3, y - k * 0.4),
            civ.ball(k * 0.65, "#47a974", x - k * 0.8, z + k * 0.5, y - k * 0.35)]


def boulder(x, z, y=0.0, s=0.25, rot=0, small=False):
    return ck("rocks-small" if small else "rocks-large", x, z, y, rot=rot, s=s)


# ───────────────────────── the castle ─────────────────────────
H = 0.70                       # the castle's plateau
KH = 1.04                      # the keep's own rock
W = 0.42                       # one wall tile
XL, XR = -1.47, 1.05           # wall centre lines (6 tiles wide)
ZB, ZF = -1.54, 0.56           # (5 tiles deep)
GX = 0.0                       # the gate on the front wall


def walls():
    p = []
    # wall-narrow: local x −0.5…0, length along z
    for i in range(1, 5):                                                  # left and right curtain
        z = ZB + i * W
        p += [ck("wall-narrow", XL + 0.105, z, H), ck("wall-narrow", XR + 0.105, z, H)]
    for i in range(1, 6):                                                  # back
        p.append(ck("wall-narrow", XL + i * W, ZB - 0.105, H, rot=90))
    for x in (-1.08, -0.74, -0.42, 0.42, 0.66):                            # front, both sides of the gate
        p.append(ck("wall-narrow", x, ZF + 0.105, H, rot=270))
    return p


def gatehouse():
    s = 0.6
    face = ZF + 0.2
    p = [box(0.5, 0.6, 0.04, "#2b2630", x=GX, z=ZF + 0.03, y=H),       # the dark passage
         ck("wall-doorway", GX, face, H, rot=270, s=s),
         ck("wall-doorway", GX, ZF - 0.14, H, rot=90, s=s),
         ck("metal-gate", GX, face - 0.09, H + 0.15, rot=90, s=0.5)]
    top = H + 1.31 * s
    p += [box(0.3, 0.17, 0.2, STONE_L, x=GX, z=ZF + 0.02, y=top - 0.02),
          *civ.gable(0.3, 0.2, 0.2, ROOF, STONE_L, x=GX, y=top + 0.15, z=ZF + 0.02, over=0.035, th=0.035),
          civ.disc(0.04, GOLD, GX, top + 0.09, ZF + 0.125)]
    for dx in (-0.39, 0.39):                                              # two turrets
        t, ty = stack(["tower-hexagon-base", "tower-hexagon-mid", "tower-hexagon-roof"], GX + dx, ZF + 0.08, H, 0.38)
        p += t + [slit(GX + dx, H + 0.26, ZF + 0.08 + 0.135)]
    return p


def bridge_and_stairs():
    face = ZF + 0.2
    # the landing opposite the gate: its own crag
    p = [crag([(-0.24, 1.2), (-0.24, 1.52), (0.3, 1.52), (0.3, 1.2)], 0.0, H - 0.02, 0.07, 11, top="#b9ad9d", step=0.2)]
    # the drawbridge (top at H + 0.04, so that it lies ON the rock's grass), rails and the two chains
    z0, z1 = ZF + 0.04, ZF + 0.72
    p += [box(0.36, 0.05, z1 - z0, WOOD, x=GX, z=(z0 + z1) / 2, y=H - 0.01)]
    p += [box(0.36, 0.006, 0.016, "#6f4a34", x=GX, z=z0 + 0.08 + i * 0.075, y=H + 0.04) for i in range(8)]
    for dx in (-0.19, 0.19):
        p += [box(0.03, 0.035, z1 - face, "#6f4a34", x=GX + dx, z=(face + z1) / 2, y=H + 0.01)]
        chain = [(0, 0.56), (-0.44, 0.05), (-0.44, 0.068), (0, 0.578)]
        p.append(civ.extrude(chain, 0.012, DARK, GX + dx, H, face))
        p[-1]["rot"] = 90
    # stone stairs from the ground (right) up to the landing
    n, x0, x1 = 13, 1.56, 0.3
    w = (x0 - x1) / n
    for i in range(n):
        x = x0 - (i + 0.5) * w
        h = (H - 0.02) * (i + 1) / n
        p += [box(w + 0.004, h, 0.3, STONE_D, x=x, z=1.36, y=0),
              box(w + 0.006, 0.022, 0.31, STONE_L, x=x, z=1.36, y=h - 0.012)]
        if i % 2 == 0:
            p.append(box(0.06, 0.1, 0.045, STONE, x=x, z=1.505, y=h))
    # landing parapet + lanterns at the foot and the top
    p += [box(0.06, 0.1, 0.045, STONE, x=x, z=1.505, y=H - 0.02) for x in (-0.19, 0.02, 0.23)]
    for x, z, y in ((1.58, 1.17, 0.03), (-0.2, 1.24, H - 0.02)):
        p += [box(0.022, 0.24, 0.022, DARK, x=x, z=z, y=y), box(0.06, 0.06, 0.06, "#ffd66b", x=x, z=z, y=y + 0.24),
              box(0.08, 0.02, 0.08, DARK, x=x, z=z, y=y + 0.3)]
    # the path: from the front corner to the foot of the stairs
    for x, z, r in ((1.66, 1.38, 0.15), (1.72, 1.56, 0.13), (1.73, 1.73, 0.14), (1.79, 1.88, 0.09)):
        p.append(cyl(r, 0.012, "#d9bd8c", x, z, 0.028, seg=9))
    return p


def corner_towers():
    p = []
    # front left: hexagon tower
    t, y = stack(["tower-hexagon-base", "tower-hexagon-mid", "tower-hexagon-roof"], XL, ZF, H, 0.54)
    p += t + [pennant(XL, ZF, y - 0.06, s=0.3), slit(XL, H + 0.38, ZF + 0.2, h=0.13)]
    # front right: the low square one
    t, y = stack(["tower-square-base", "tower-square-top-roof"], XR, ZF, H, 0.5)
    p += t + [slit(XR, H + 0.24, ZF + 0.25, h=0.13), slit(XR + 0.25, H + 0.24, ZF, side=True, h=0.13)]
    # back right: the second tallest
    t, y = stack(["tower-square-base", "tower-square-mid-windows", "tower-square-top-roof-high-windows"], XR, ZB, H, 0.52)
    p += t + [pennant(XR, ZB, y - 0.08, s=0.34)]
    # back left: slim hexagon
    t, y = stack(["tower-hexagon-base", "tower-hexagon-mid", "tower-hexagon-mid", "tower-hexagon-roof-secondary"], XL, ZB, H, 0.6)
    p += t + [pennant(XL, ZB, y - 0.08, s=0.34)]
    return p


def keep():
    x, z, s = 0.0, -1.14, 0.66
    p = [crag([(-0.52, -1.6), (-0.58, -0.95), (-0.3, -0.64), (0.34, -0.66), (0.6, -1.0), (0.52, -1.6)], H - 0.02, KH, 0.09, 5,
              top="#b9ad9d", step=0.2)]
    t, y = stack(["tower-square-base", "tower-square-mid-windows", "tower-square-mid-windows",
                  "tower-square-top-roof-high-windows"], x, z, KH, s)
    p += t + [pennant(x, z, y - 0.08, s=0.55)]
    p += [civ.arch(0.15, 0.24, WOOD, x, KH, z + 0.356, t=0.014), slit(x + 0.358, KH + 0.3, z, side=True, h=0.14)]
    # a slim stair turret on the keep's front corner
    tx, tz = x - 0.31, z + 0.31
    p += [cyl(0.11, 1.55, STONE_L, tx, tz, KH), cyl(0.13, 0.05, STONE_D, tx, tz, KH + 1.55),
          cyl(0.145, 0.42, ROOF, tx, tz, KH + 1.6, top=0.0), civ.ball(0.024, GOLD, tx, tz, KH + 2.0)]
    p += [slit(tx, KH + h, tz + 0.108, w=0.035, h=0.09) for h in (0.45, 0.85, 1.25)]
    # two long banners (one plain colour with a golden disc) on the keep's sunny sides
    for dz in (-0.17, 0.17):
        bx = x + s * 0.47 + 0.008
        p += [box(0.012, 0.42, 0.11, ROOF, x=bx, z=z + dz, y=KH + 0.3), box(0.02, 0.022, 0.14, GOLD, x=bx, z=z + dz, y=KH + 0.72),
              civ.disc(0.032, GOLD, bx + 0.008, KH + 0.58, z + dz, 90)]
    return p


def palas():
    """The great hall next to the keep."""
    x, z, w, d, h = -0.74, -1.18, 0.5, 0.76, 0.76
    p = [box(d + 0.04, 0.08, w + 0.04, STONE_D, x=x, z=z, y=H),
         box(d, h, w, STONE_L, x=x, z=z, y=H),
         box(d + 0.02, 0.035, w + 0.02, STONE_D, x=x, z=z, y=H + 0.46),
         *civ.gable(w, 0.36, d, ROOF, STONE_L, x=x, y=H + h, z=z, rot=90, over=0.04, th=0.04)]
    for dx in (-0.21, 0.0, 0.21):
        p += [civ.arch(0.08, 0.17, DARK, x + dx, H + 0.47, z + w / 2 + 0.004, t=0.012),
              slit(x + dx, H + 0.17, z + w / 2 + 0.004, h=0.14)]
    return p


def courtyard():
    p = [box(2.28, 0.012, 1.88, "#cdbfa8", x=(XL + XR) / 2, z=(ZB + ZF) / 2, y=H)]
    y = H + 0.012
    # a half-timbered cottage by the left wall
    p += house(-1.05, -0.42, y, 0.34, 0.5, 0.34, 0.24, "#efe4cc", "#a5553f", windows=True)
    p += [box(0.02, 0.34, 0.02, WOOD, x=-1.05 + i * 0.165, z=-0.165, y=y) for i in (-1, 0, 1)]
    # the well
    wx, wz = 0.42, -0.2
    p += [cyl(0.14, 0.11, STONE_D, wx, wz, y, seg=10), cyl(0.1, 0.012, "#4aa3c9", wx, wz, y + 0.11, seg=10),
          box(0.022, 0.26, 0.022, WOOD, x=wx - 0.115, z=wz, y=y), box(0.022, 0.26, 0.022, WOOD, x=wx + 0.115, z=wz, y=y),
          *civ.gable(0.26, 0.11, 0.18, ROOF_D, WOOD, x=wx, y=y + 0.26, z=wz, rot=90, over=0.03, th=0.025)]
    p += [part(HOL + "bench", x=-0.2, z=-0.45, y=y, scale=0.2), bush(0.72, -0.05, y, 0.5), bush(-0.55, 0.22, y, 0.4),
          part(SUB + "tree-small", x=0.7, z=-0.62, y=y, scale=0.55),
          box(0.1, 0.09, 0.1, WOOD, x=-0.68, z=-0.55, y=y), box(0.08, 0.07, 0.08, "#a5764f", x=-0.57, z=-0.56, y=y)]
    return p


def hill():
    # lower grassy terrace all around, then the castle's rock
    p = [box(3.92, 0.03, 3.92, "#8fcf6f")]
    p.append(crag([(-1.78, -1.82), (-1.82, 0.3), (-1.55, 0.86), (-0.7, 0.98), (0.5, 0.92), (1.45, 0.86), (1.72, 0.25),
                   (1.74, -0.9), (1.55, -1.8)], 0.02, 0.25, 0.09, 2, top=GRASS_TOPS[0]))
    p.append(crag([(-1.66, -1.76), (-1.7, -0.3), (-1.68, 0.7), (-1.2, 0.84), (-0.6, 0.72), (-0.1, 0.8), (0.55, 0.74),
                   (1.02, 0.84), (1.32, 0.72), (1.28, -0.2), (1.34, -1.0), (1.22, -1.76), (-0.2, -1.8)],
                  0.22, H, 0.13, 7, top=GRASS_TOPS[1]))
    # outcrops and boulders that break the outline
    p += [crag([(1.2, -0.6), (1.2, -0.1), (1.55, -0.12), (1.58, -0.55)], 0.2, 0.42, 0.08, 21, step=0.18),
          crag([(-1.45, 0.72), (-1.45, 1.0), (-1.1, 1.02), (-1.02, 0.74)], 0.0, 0.34, 0.07, 22, step=0.18),
          crag([(0.62, 0.72), (0.62, 1.0), (0.95, 0.98), (1.0, 0.74)], 0.0, 0.4, 0.07, 23, step=0.18)]
    p += [boulder(1.62, 0.55, 0.0, 0.24), boulder(-1.7, 0.75, 0.0, 0.22, rot=90), boulder(-0.55, 0.98, 0.02, 0.2, rot=180),
          boulder(1.55, -1.35, 0.2, 0.2, rot=40), boulder(0.6, 0.95, 0.02, 0.16, small=True), boulder(1.45, 0.98, 0.0, 0.16, small=True, rot=120)]
    return p


def moat():
    """A small pond under the rock, front left."""
    outline = [(-1.72, 1.34), (-1.5, 1.13), (-1.05, 1.18), (-0.62, 1.1), (-0.4, 1.34), (-0.52, 1.68), (-1.0, 1.82), (-1.55, 1.72)]
    cx, cz = -1.06, 1.45
    faces = [([[cx, 0.042, cz], [b[0], 0.042, b[1]], [a[0], 0.042, a[1]]], "#62bde6")
             for a, b in zip(outline, outline[1:] + outline[:1])]
    p = [mesh(faces)]
    rnd = random.Random(4)
    for a, b in zip(outline, outline[1:] + outline[:1]):
        for i in range(3):
            x, z = a[0] + (b[0] - a[0]) * i / 3, a[1] + (b[1] - a[1]) * i / 3
            p.append(cyl(rnd.uniform(0.05, 0.075), rnd.uniform(0.04, 0.065), rnd.choice(("#b4a898", "#a09389")), x, z, 0.02, seg=6))
    p += [part(NAT + "lily_large", x=-1.3, z=1.5, y=0.043, scale=0.8), part(NAT + "lily_small", x=-0.8, z=1.35, y=0.043),
          part(NAT + "lily_small", x=-0.95, z=1.62, y=0.043)]
    return p


def green():
    p = []
    # left side and back-left
    p += [pine(-1.82, -1.35, 0.22, 0.4), pine(-1.83, -0.8, 0.22, 0.32), leaf(-1.82, -0.25, 0.22, 0.62), pine(-1.8, 0.3, 0.22, 0.42)]
    # right side
    p += [pine(1.62, -1.7, 0.24, 0.4), leaf(1.64, -0.95, 0.24, 0.65), pine(1.6, -0.05, 0.24, 0.36), pine(1.76, 0.3, 0.03, 0.46),
          leaf(1.62, 0.82, 0.03, 0.66)]
    # the right flank: shrubs on the ledges
    p += [bush(1.5, -0.45, 0.25, 0.7), bush(1.55, -1.35, 0.25, 0.55), bush(1.5, 0.35, 0.25, 0.65), bush(1.82, -0.55, 0.03, 0.6),
          bush(1.84, -1.2, 0.03, 0.45), pine(1.84, -0.15, 0.03, 0.26), pine(1.52, -0.65, 0.25, 0.26),
          pine(1.8, -1.75, 0.03, 0.34)]
    # the front
    p += [pine(-1.72, 1.0, 0.03, 0.46), leaf(-0.56, 0.9, 0.24, 0.52), pine(-0.95, 0.93, 0.24, 0.3), pine(1.5, 1.02, 0.03, 0.32),
          pine(0.45, 1.8, 0.03, 0.3), leaf(0.82, 1.77, 0.03, 0.5), bush(1.24, 1.72, s=0.7), bush(-0.2, 1.72), bush(0.1, 1.78, s=0.45),
          bush(-1.78, 1.75, s=0.7), bush(-1.2, 0.93, 0.24, 0.5), bush(0.55, 1.05, 0.03, 0.5)]
    p += [part(NAT + f"flower_{c}", x=x, z=z, y=0.03, scale=0.55) for c, x, z in (
        ("redA", -0.3, 1.82), ("yellowA", -0.08, 1.66), ("purpleA", 0.3, 1.68), ("yellowB", 1.38, 1.82), ("redB", -1.8, 1.5))]
    return p


def recipe():
    parts = civ.flat([hill(), moat(), courtyard(), walls(), keep(), palas(), corner_towers(), gatehouse(),
                      bridge_and_stairs(), green()])
    return {"id": "cand-castle", "level": 3, "kind": "building", "nameSK": "Hrad", "nameEN": "Castle", "nameCS": "Hrad",
            "footprint": [4, 4], "parts": parts}


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    with open(f"{OUT}/recipes.json", "w") as f:
        json.dump([recipe()], f, indent=1)
    if "--no-render" not in sys.argv:
        subprocess.run(["swift", "tools/render/render_sprites.swift", f"{OUT}/recipes.json", OUT], check=True,
                       env={**os.environ, "DEVELOPER_DIR": "/Applications/Xcode.app/Contents/Developer"})
