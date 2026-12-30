#!/usr/bin/env python3
"""Candidate renders in the style of Bratislava Castle ("the upturned table"), 4×4, two variants.

NOT part of recipes.json – nothing is installed into assets/sprites.

    build/l3-candidates/castle/ba/recipes.json        the two recipes (cand-castle-ba-a / -b)
    build/l3-candidates/castle/ba/obj/                generated rock and roof solids
    build/l3-candidates/castle/L3/cand-castle-ba-*.png

a: red-orange roofs, the rider statue on the terrace, a red pennant on the Crown Tower.
b: slate-blue roofs, a formal garden instead of the statue, round-crowned trees, a small vineyard, golden pennants.

Usage (repo root; the renderer needs the Bash sandbox DISABLED):

    python3 tools/render/l3_castle_ba.py               # recipes + render
    python3 tools/render/l3_castle_ba.py --no-render   # recipes only
"""
import json
import math
import os
import random
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import l3_castle as base                                                # noqa: E402
import l3_civic as civ                                                  # noqa: E402
from make_recipes import part, box, HOL, NAT                            # noqa: E402

RENDER_OUT = "build/l3-candidates/castle"
OUT = RENDER_OUT + "/ba"
base.OUT = civ.OUT = OUT           # generated solids go under our folder (l3_castle.py itself is unchanged)

WALL, TRIM, STONE, STONE_D, STONE_L = "#f6f1e6", "#d9ceb9", "#c9bfb1", "#a89d92", "#e4dccd"
PANE, DARK, GOLD, PAVE, BRONZE = "#4a4f66", "#3a3440", "#efbe45", "#d8ccb6", "#54493c"
ROOFS = {  # two tile shades + ridge
    "a": ("#d2603f", "#c45234", "#96392a"),
    "b": ("#587397", "#4e678a", "#384a68"),
}

# the lot: the palace block stands at the back, the terrace in front of it
H = 0.45                                    # top of the hill
X0, X1, Z0, Z1 = -1.36, 1.22, -1.66, 0.30   # palace walls
CX = (X0 + X1) / 2
WH = 0.92                                   # wall height (3 storeys)
EAVE = H + WH
RISE = 0.44
FRONT = 1.08                                # the terrace's rampart
T, TC = 0.50, 0.68                          # corner tower / Crown Tower width
SKIN = 0.0001                               # invisible: breaks ties between two faces in one plane


# ───────────────────────── roofs ─────────────────────────
def quad(a, b, c, d, col):
    """Two triangles facing up (or outwards-and-up)."""
    out = []
    for p, q, r in ((a, b, c), (a, c, d)):
        u, v = [q[i] - p[i] for i in range(3)], [r[i] - p[i] for i in range(3)]
        if u[2] * v[0] - u[0] * v[2] < 0:
            q, r = r, q
        out.append(((p, q, r), col))
    return out


def rect(x0, x1, z0, z1, y):
    return [[x0, y, z0], [x1, y, z0], [x1, y, z1], [x0, y, z1]]


def slopes(lo, hi, cols, bands):
    """The four sloping faces between two rectangles, in tile courses of two shades."""
    faces = []
    for i in range(4):
        j = (i + 1) % 4
        mix = lambda k, t: [lo[k][n] + (hi[k][n] - lo[k][n]) * t for n in range(3)]
        for b in range(bands):
            faces += quad(mix(i, b / bands), mix(j, b / bands), mix(j, (b + 1) / bands), mix(i, (b + 1) / bands),
                          cols[b % 2])
    return faces


def palace_roof(cols):
    over, half = 0.045, 0.31
    outer = rect(X0 - over, X1 + over, Z0 - over, Z1 + over, EAVE)
    ridge = rect(X0 + half, X1 - half, Z0 + half, Z1 - half, EAVE + RISE)
    inner = rect(X0 + 2 * half, X1 - 2 * half, Z0 + 2 * half, Z1 - 2 * half, EAVE)
    p = [base.mesh(slopes(outer, ridge, cols, 7) + slopes(inner, ridge, cols, 7))]
    # ridge caps
    rx0, rx1, rz0, rz1 = X0 + half, X1 - half, Z0 + half, Z1 - half
    for z in (rz0, rz1):
        p.append(box(rx1 - rx0 + 0.04, 0.03, 0.045, cols[2], x=(rx0 + rx1) / 2, z=z, y=EAVE + RISE - 0.015))
    for x in (rx0, rx1):
        p.append(box(0.045, 0.03, rz1 - rz0 + 0.04, cols[2], x=x, z=(rz0 + rz1) / 2, y=EAVE + RISE - 0.015))
    # dormers on the two roofs the camera sees, chimneys on the ridges
    for x in (CX - 0.45, CX, CX + 0.45):
        z = Z1 - 0.09
        p += [box(0.11, 0.09, 0.09, WALL, x=x, z=z, y=EAVE + 0.09), box(0.05, 0.055, 0.008, PANE, x=x, z=z + 0.048, y=EAVE + 0.11),
              *civ.gable(0.11, 0.065, 0.09, cols[2], WALL, x=x, y=EAVE + 0.18, z=z, over=0.02, th=0.02)]
    for z in (-1.0, -0.42):
        x = X1 - 0.09
        p += [box(0.09, 0.09, 0.11, WALL, x=x, z=z, y=EAVE + 0.09), box(0.008, 0.055, 0.05, PANE, x=x + 0.048, z=z, y=EAVE + 0.11),
              *civ.gable(0.11, 0.065, 0.09, cols[2], WALL, x=x, y=EAVE + 0.18, z=z, rot=90, over=0.02, th=0.02)]
    for x, z in ((CX - 0.3, rz0), (CX + 0.38, rz0), (CX + 0.22, rz1), (rx1, -0.75)):
        p += [box(0.075, 0.16, 0.075, WALL, x=x, z=z, y=EAVE + RISE - 0.04),
              box(0.095, 0.03, 0.095, STONE_D, x=x, z=z, y=EAVE + RISE + 0.12)]
    return p


# ───────────────────────── walls, windows, towers ─────────────────────────
def window(x, y, z, side=False, w=0.075, h=0.14, hood=False):
    """A pane in a pale stone frame on a wall facing +z (or +x with side=True); (x, z) is a point ON the wall."""
    def slab(dw, dh, t, col, out, yy):
        if side:
            return box(t, dh, dw, col, x=x + out, z=z, y=yy)
        return box(dw, dh, t, col, x=x, z=z + out, y=yy)
    p = [slab(w + 0.035, h + 0.035, 0.012, TRIM, 0.004, y - 0.0175), slab(w, h, 0.012, PANE, 0.008, y),
         slab(0.008, h, 0.006, TRIM, 0.015, y)]
    if hood:
        p.append(slab(w + 0.055, 0.022, 0.03, TRIM, 0.014, y + h + 0.025))
    return p


STOREYS = ((0.17, 0.12, False), (0.42, 0.16, True), (0.71, 0.12, False))     # (y above H, height, hood)


def palace_walls():
    d, w = Z1 - Z0, X1 - X0
    g = 0.62                                   # wing depth; the courtyard stays open in the middle
    p = []
    wings = ((CX, Z0 + g / 2, w, g, 0, -1), (CX, Z1 - g / 2, w, g, 0, 1),
             (X0 + g / 2, (Z0 + Z1) / 2, g, d - 2 * g, -1, 0), (X1 - g / 2, (Z0 + Z1) / 2, g, d - 2 * g, 1, 0))
    for x, z, ww, wd, ox, oz in wings:
        p.append({**box(ww, WH, wd, WALL, x=x, z=z, y=H), "chamfer": 0})   # no groove where wings meet
        for extra, high, col, y in ((0.015, 0.12, STONE, H), (0.015, 0.022, TRIM, H + 0.37), (0.035, 0.045, TRIM, EAVE - 0.045)):
            # the mouldings stick out on the outer side only
            # On the two courtyard walls the camera sees, a moulding would end exactly in the wall's plane and flicker
            # between renders: the back wing's (+z) stands SKIN proud of it, the left wing's (+x) stops SKIN short.
            dw, dd = (-SKIN if ox < 0 else 0.0), (SKIN if oz < 0 else 0.0)
            p.append(box(ww + (extra if ox else 2 * extra) + dw, high, wd + (extra if oz else 0) + dd, col,
                         x=x + ox * extra / 2 + dw / 2, z=z + oz * extra / 2 + dd / 2, y=y))
    p.append(box(w - 2 * g, 0.012, d - 2 * g, PAVE, x=CX, z=(Z0 + Z1) / 2, y=H))
    for i in range(5):                          # courtyard windows on the two inner walls the camera sees
        x = X0 + g + (i + 0.5) * (w - 2 * g) / 5
        for y, h, hood in STOREYS:
            p += window(x, H + y, Z0 + g, h=h)
    for i in range(3):
        z = Z0 + g + (i + 0.5) * (d - 2 * g) / 3
        for y, h, hood in STOREYS:
            p += window(X0 + g, H + y, z, side=True, h=h)
    # front (+z): seven bays between the two towers, the door in the middle
    left, right = X0 - 0.08 + TC, X1 + 0.05 - T
    mid = (left + right) / 2
    step = (right - left) / 7
    for i in range(7):
        x = left + (i + 0.5) * step
        for y, h, hood in STOREYS:
            if i == 3 and y < 0.4:
                continue
            p += window(x, H + y, Z1 + 0.015, h=h, hood=hood)
    p += [box(0.25, 0.33, 0.04, STONE_L, x=mid, z=Z1 + 0.02, y=H),
          civ.arch(0.16, 0.28, DARK, mid, H, Z1 + 0.045, t=0.012),
          box(0.3, 0.035, 0.07, TRIM, x=mid, z=Z1 + 0.035, y=H + 0.33)]
    # side (+x): five bays
    back, front = Z0 - 0.05 + T, Z1 + 0.05 - T
    for i in range(5):
        z = back + (i + 0.5) * (front - back) / 5
        for y, h, hood in STOREYS:
            p += window(X1 + 0.015, H + y, z, side=True, w=0.07, h=h, hood=hood)
    return p


def pyramid_roof(cx, cz, t, y, rise, cols):
    """A steep pyramid with a small flare at the eaves, a golden finial on top."""
    a, b = t / 2 + 0.055, t / 2 - 0.035
    eave = rect(cx - a, cx + a, cz - a, cz + a, y)
    knee = rect(cx - b, cx + b, cz - b, cz + b, y + rise * 0.22)
    tip = rect(cx - 0.012, cx + 0.012, cz - 0.012, cz + 0.012, y + rise)
    top = y + rise
    return [base.mesh(slopes(eave, knee, cols, 1) + slopes(knee, tip, cols, 5)),
            box(2 * a, 0.02, 2 * a, cols[2], x=cx, z=cz, y=y - 0.019),
            box(0.014, 0.1, 0.014, GOLD, x=cx, z=cz, y=top - 0.015), civ.ball(0.028, GOLD, cx, cz, top + 0.02)]


def tower(cx, cz, t, h, rise, cols):
    y1 = H + h
    p = [box(t, h, t, WALL, x=cx, z=cz, y=H),
         box(t + 0.03, 0.022, t + 0.03, TRIM, x=cx, z=cz, y=H + 1.36 if t == TC else H + 1.03), box(t + 0.03, 0.14, t + 0.03, STONE, x=cx, z=cz, y=H),
         box(t + 0.03, 0.022, t + 0.03, TRIM, x=cx, z=cz, y=H + 0.37),
         box(t + 0.035, 0.035, t + 0.035, TRIM, x=cx, z=cz, y=EAVE - 0.04),
         box(t + 0.07, 0.05, t + 0.07, TRIM, x=cx, z=cz, y=y1 - 0.05)]
    for d in (-t * 0.22, t * 0.22):
        for y, wh, hood in STOREYS:
            p += window(cx + d, H + y, cz + t / 2 + 0.015, h=wh, hood=hood)
            p += window(cx + t / 2 + 0.015, H + y, cz + d, side=True, h=wh, hood=hood)
        for y in ((1.11, 1.42) if t == TC else (1.16,)):
            wh = 0.17 if t == TC else 0.2
            p += window(cx + d, H + y, cz + t / 2 + 0.004, h=wh, hood=True)
            p += window(cx + t / 2 + 0.004, H + y, cz + d, side=True, h=wh, hood=True)
    return p + pyramid_roof(cx, cz, t, y1, rise, cols)


def towers(cols):
    spots = {  # corner: centre, width, height, roof rise
        "back": (X0 - 0.05 + T / 2, Z0 - 0.05 + T / 2, T, 1.54, 0.44),
        "right": (X1 + 0.05 - T / 2, Z0 - 0.05 + T / 2, T, 1.54, 0.44),
        "front": (X1 + 0.05 - T / 2, Z1 + 0.05 - T / 2, T, 1.54, 0.44),
        "crown": (X0 - 0.08 + TC / 2, Z1 + 0.08 - TC / 2, TC, 1.86, 0.58),
    }
    return [tower(*s, cols) for s in spots.values()], spots


def pennant(x, z, y, col):
    """Our own plain pennant on a pole (one colour, no arms, no flag colours)."""
    return [box(0.022, 0.34, 0.022, DARK, x=x, z=z, y=y),
            civ.extrude([(0, -0.075), (0.27, 0.0), (0, 0.075)], 0.012, col, x + 0.011, y + 0.26, z),
            civ.ball(0.024, GOLD, x, z, y + 0.33)]


# ───────────────────────── hill, rampart, gate, stairs ─────────────────────────
def hill():
    p = [box(3.92, 0.03, 3.92, "#8fcf6f")]
    p.append(base.crag([(-1.72, -1.8), (-1.78, 0.2), (-1.66, 1.2), (-0.8, 1.32), (0.2, 1.22), (1.2, 1.32), (1.68, 1.08),
                        (1.72, -0.4), (1.62, -1.78)], 0.02, 0.2, 0.1, 31, top=base.GRASS_TOPS[0]))
    p.append(base.crag([(-1.56, -1.78), (-1.58, -0.2), (-1.56, FRONT + 0.05), (-0.6, FRONT + 0.09), (0.4, FRONT + 0.05),
                        (1.46, FRONT + 0.07), (1.5, 0.2), (1.46, -1.0), (1.44, -1.78), (0.0, -1.8)],
                       0.17, H, 0.15, 37, top=base.GRASS_TOPS[1]))
    p += [base.boulder(-1.74, 1.3, 0.0, 0.2, rot=40), base.boulder(1.74, 1.3, 0.0, 0.18, rot=120),
          base.boulder(1.76, -0.9, 0.0, 0.2, rot=200), base.boulder(0.7, 1.36, 0.0, 0.14, small=True)]
    return p


def paving(gx):
    return [box(2.92, 0.012, FRONT - Z1, PAVE, x=-0.04, z=(Z1 + FRONT) / 2, y=H),
            box(0.36, 0.014, FRONT - Z1, "#e9dfc9", x=gx, z=(Z1 + FRONT) / 2, y=H + 0.001)]


def rampart(gx):
    """A low wall round the terrace, with little corner bastions."""
    p = []

    def run(x0, z0, x1, z1):
        w, d = abs(x1 - x0) + 0.09, abs(z1 - z0) + 0.09
        cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
        p.extend([box(w, 0.33, d, STONE_L, x=cx, z=cz, y=H - 0.2), box(w + 0.025, 0.03, d + 0.025, STONE_D, x=cx, z=cz, y=H + 0.13)])

    run(-1.52, FRONT, gx - 0.34, FRONT)
    run(gx + 0.34, FRONT, 1.44, FRONT)
    run(1.44, Z1, 1.44, FRONT)
    run(-1.52, Z1, -1.52, FRONT)
    for x, z in ((-1.52, FRONT), (1.44, FRONT), (1.44, Z1), (-1.52, Z1)):
        p += [box(0.17, 0.46, 0.17, STONE_L, x=x, z=z, y=H - 0.25), box(0.2, 0.035, 0.2, STONE_D, x=x, z=z, y=H + 0.21),
              civ.ball(0.04, STONE_D, x, z, H + 0.235)]
    return p


def gate(gx):
    """A small baroque gate: two pillars, a round arch, a curved gable, two stone balls."""
    z, p = FRONT, []
    spring, r, top = 0.25, 0.17, 0.47
    for s in (-1, 1):
        x = gx + s * 0.245
        p += [box(0.15, top, 0.17, STONE_L, x=x, z=z, y=H), box(0.18, 0.06, 0.2, STONE, x=x, z=z, y=H),
              box(0.18, 0.025, 0.2, STONE, x=x, z=z, y=H + spring - 0.01),
              box(0.05, 0.05, 0.05, STONE, x=x, z=z, y=H + top + 0.06), civ.ball(0.05, STONE_D, x, z, H + top + 0.1)]
    pts = [(r * math.cos(math.pi - math.pi * i / 10), spring + r * math.sin(math.pi * i / 10)) for i in range(11)]
    for (ax, ay), (bx, by) in zip(pts, pts[1:]):
        p.append(civ.extrude([(ax, ay), (bx, by), (bx, top), (ax, top)], 0.14, STONE_L, gx, H, z))
    p += [box(0.68, 0.05, 0.22, STONE, x=gx, z=z, y=H + top),
          civ.extrude([(0.2 * math.cos(math.pi * i / 12), 0.14 * math.sin(math.pi * i / 12)) for i in range(13)],
                      0.1, STONE_L, gx, H + top + 0.05, z),
          civ.disc(0.042, GOLD, gx, H + top + 0.11, z + 0.055)]
    return p


def stairs(gx):
    n, z0, z1 = 10, FRONT + 0.07, 1.86
    d = (z1 - z0) / n
    p = []
    for i in range(n):
        z = z1 - (i + 0.5) * d
        h = H * (i + 1) / n
        p += [box(0.44, h, d + 0.004, STONE_D, x=gx, z=z, y=0), box(0.45, 0.02, d + 0.006, STONE_L, x=gx, z=z, y=h - 0.01)]
    length = z1 - z0
    for s in (-1, 1):                       # sloping cheek walls (rot 90: local x runs towards −z)
        cheek = civ.extrude([(0, 0), (-length, 0), (-length, 0.07), (0, H + 0.09)], 0.06, STONE_L, gx + s * 0.25, 0, z0)
        cheek["rot"] = 90
        p += [cheek, box(0.1, 0.13, 0.1, STONE_L, x=gx + s * 0.25, z=z1 + 0.02, y=0),
              civ.ball(0.038, STONE_D, gx + s * 0.25, z1 + 0.02, 0.125)]
    return p


def lamp(x, z, y=H):
    return [box(0.022, 0.24, 0.022, DARK, x=x, z=z, y=y), box(0.06, 0.06, 0.06, "#ffd66b", x=x, z=z, y=y + 0.24),
            box(0.08, 0.02, 0.08, DARK, x=x, z=z, y=y + 0.3)]


# ───────────────────────── terrace: statue (a) / garden (b) ─────────────────────────
def statue(x, z):
    """A rider on a horse, side view towards the front; plain solids."""
    y = H + 0.012
    p = [box(0.5, 0.05, 0.3, STONE_D, x=x, z=z, y=y), box(0.4, 0.17, 0.2, STONE_L, x=x, z=z, y=y + 0.05),
         box(0.44, 0.035, 0.24, STONE_D, x=x, z=z, y=y + 0.22)]
    t = y + 0.255                              # top of the plinth
    flat = lambda pts, th=0.08, dz=0.0: civ.extrude(pts, th, BRONZE, x, t, z + dz)
    for dx, dz in ((-0.11, 0.028), (-0.075, -0.028), (0.085, -0.028)):
        p.append(box(0.028, 0.11, 0.028, BRONZE, x=x + dx, z=z + dz, y=t))
    p += [flat([(0.09, 0.12), (0.16, 0.085), (0.175, 0.105), (0.11, 0.16)], 0.028, 0.03),     # raised foreleg
          box(0.026, 0.06, 0.026, BRONZE, x=x + 0.162, z=z + 0.03, y=t + 0.035),
          flat([(-0.14, 0.095), (0.11, 0.095), (0.13, 0.19), (-0.13, 0.19)], 0.1),              # body
          flat([(0.05, 0.16), (0.13, 0.17), (0.2, 0.3), (0.14, 0.32)], 0.06),                   # neck
          flat([(0.14, 0.3), (0.16, 0.34), (0.25, 0.27), (0.23, 0.235)], 0.055),                # head
          flat([(-0.13, 0.185), (-0.17, 0.17), (-0.21, 0.05), (-0.17, 0.05)], 0.035),           # tail
          flat([(-0.05, 0.18), (0.035, 0.18), (0.025, 0.32), (-0.04, 0.32)], 0.07),             # rider
          civ.ball(0.038, BRONZE, x - 0.005, z, t + 0.315),
          flat([(0.0, 0.27), (0.025, 0.25), (0.12, 0.38), (0.095, 0.4)], 0.025, 0.045),         # raised arm
          box(0.028, 0.11, 0.02, BRONZE, x=x - 0.005, z=z + 0.058, y=t + 0.09)]
    return p


def garden(gx):
    p = []
    hedge, soil = "#3f9260", "#a9805c"
    for x0, x1 in ((-1.3, gx - 0.3), (gx + 0.3, 1.3)):
        cx, w = (x0 + x1) / 2, x1 - x0
        z0, z1 = 0.5, 0.96
        p.append(box(w, 0.012, z1 - z0, soil, x=cx, z=(z0 + z1) / 2, y=H + 0.012))
        for z in (z0, z1):
            p.append(box(w + 0.05, 0.075, 0.05, hedge, x=cx, z=z, y=H + 0.012))
        for x in (x0, x1):
            p.append(box(0.05, 0.075, z1 - z0, hedge, x=x, z=(z0 + z1) / 2, y=H + 0.012))
        flowers = ("#e8574a", "#f2c14e", "#d76aa8", "#f5f3ee")
        n = max(2, int(w / 0.12))
        for i in range(n):
            for j, z in enumerate((0.62, 0.84)):
                p.append(civ.ball(0.042, flowers[(i // 2 + j * 2) % 4], x0 + (i + 0.5) * w / n, z, H - 0.005))
        for x in (x0, x1):
            for z in (z0, z1):
                p += [civ.cyl(0.055, 0.17, "#2f7d53", x=x, z=z, y=H + 0.07, seg=7, top=0.0)]
        p += [civ.cyl(0.05, 0.1, "#3f9e6e", x=cx, z=0.73, y=H + 0.012, seg=7), civ.ball(0.085, "#47a974", cx, 0.73, H + 0.07)]
    return p


def vineyard():
    """Little Carpathian vines on the front left, below the rock."""
    p = []
    for z in (1.5, 1.68, 1.84):
        p.append(box(1.12, 0.018, 0.09, "#b98a5e", x=-1.18, z=z, y=0.02))
        for i in range(8):
            x = -1.68 + i * 0.145
            p += [box(0.016, 0.14, 0.016, "#8a5f42", x=x, z=z, y=0.02), civ.ball(0.052, ("#5fa848", "#6fb852")[i % 2], x + 0.035, z, 0.055)]
            if i % 3 == 1:
                p.append(civ.ball(0.024, "#7c4a8c", x + 0.05, z + 0.05, 0.055))
    return p


# ───────────────────────── greenery ─────────────────────────
def green(variant, gx):
    pine, leaf, bush = base.pine, base.leaf, base.bush
    p = []
    ledge = 0.19
    if variant == "a":
        p += [pine(-1.78, -1.6, ledge, 0.38), pine(-1.8, -1.05, ledge, 0.3), leaf(-1.78, -0.45, ledge, 0.62),
              pine(-1.8, 0.2, ledge, 0.38), pine(-1.76, 0.8, ledge, 0.3)]
        p += [pine(1.72, -1.6, ledge, 0.36), leaf(1.74, -0.95, ledge, 0.6), pine(1.74, -0.3, ledge, 0.3),
              pine(1.76, 0.35, 0.03, 0.4), leaf(1.72, 0.95, 0.03, 0.6)]
        p += [pine(-1.74, 1.55, 0.03, 0.46), pine(-1.38, 1.74, 0.03, 0.34), leaf(-1.02, 1.58, 0.03, 0.55),
              pine(-0.62, 1.72, 0.03, 0.3), pine(0.95, 1.66, 0.03, 0.42), leaf(1.33, 1.7, 0.03, 0.55), pine(1.72, 1.6, 0.03, 0.34)]
        p += [bush(x, z, y, s) for x, z, y, s in (
            (-1.3, 1.34, 0.19, 0.7), (-0.75, 1.36, 0.19, 0.55), (0.5, 1.34, 0.19, 0.6), (1.4, 1.34, 0.19, 0.65),
            (-0.7, 1.84, 0.03, 0.6), (0.55, 1.82, 0.03, 0.7), (1.62, 0.6, 0.19, 0.55), (-1.72, 0.5, 0.19, 0.6),
            (1.7, -0.65, 0.19, 0.5), (-1.42, 0.55, H, 0.55), (1.3, 0.55, H, 0.5))]
        p += [part(NAT + f"flower_{c}", x=x, z=z, y=0.03, scale=0.55) for c, x, z in (
            ("redA", -0.45, 1.62), ("yellowA", 0.45, 1.66), ("purpleA", -0.3, 1.85), ("yellowB", 1.14, 1.86), ("redB", 1.58, 1.82))]
    else:
        p += [leaf(-1.78, -1.55, ledge, 0.7), leaf(-1.8, -1.0, ledge, 0.55), pine(-1.8, -0.5, ledge, 0.3),
              leaf(-1.78, 0.05, ledge, 0.7), leaf(-1.76, 0.75, ledge, 0.55)]
        p += [leaf(1.72, -1.55, ledge, 0.6), leaf(1.74, -0.95, ledge, 0.72), leaf(1.72, -0.35, ledge, 0.55),
              pine(1.78, 0.3, 0.03, 0.32), pine(1.76, 0.75, 0.03, 0.42)]
        p += [leaf(0.62, 1.6, 0.03, 0.6), leaf(1.02, 1.76, 0.03, 0.48), leaf(1.42, 1.52, 0.03, 0.72),
              pine(1.76, 1.72, 0.03, 0.34), leaf(-0.36, 1.66, 0.03, 0.42)]
        p += [bush(x, z, y, s) for x, z, y, s in (
            (-1.3, 1.34, 0.19, 0.55), (0.55, 1.34, 0.19, 0.65), (0.95, 1.36, 0.19, 0.5), (1.45, 1.34, 0.19, 0.6),
            (1.68, 1.1, 0.03, 0.7), (1.7, -0.02, 0.19, 0.55), (-1.72, 0.45, 0.19, 0.55), (0.45, 1.84, 0.03, 0.55))]
        p += vineyard()
    p += [bush(1.42, z, H, s) for z, s in ((-1.55, 0.5), (-1.12, 0.38), (-0.62, 0.48), (-0.2, 0.36))]
    p += [pine(1.4, -0.88, H, 0.2), pine(1.4, -0.4, H, 0.2), pine(1.4, -1.35, H, 0.2)]
    return p


def recipe(variant):
    random.seed(1)
    cols = ROOFS[variant]
    mid = (X0 - 0.08 + TC + X1 + 0.05 - T) / 2          # the door's axis; gate and stairs share it
    tw, spots = towers(cols)
    crown = spots["crown"]
    parts = [hill(), paving(mid), palace_walls(), palace_roof(cols), tw, rampart(mid), gate(mid), stairs(mid)]
    top = H + crown[3] + crown[4] + 0.02
    if variant == "a":
        parts += [pennant(crown[0], crown[1], top, "#d8453a"), statue(0.78, 0.66), lamp(mid - 0.3, 0.9), lamp(mid + 0.3, 0.9)]
    else:
        parts += [pennant(crown[0], crown[1], top, GOLD), garden(mid)]
    parts += green(variant, mid)
    return {"id": f"cand-castle-ba-{variant}", "level": 3, "kind": "building", "nameSK": "Hrad", "nameEN": "Castle",
            "nameCS": "Hrad", "footprint": [4, 4], "parts": civ.flat(parts)}


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    recipes = [recipe("a"), recipe("b")]
    with open(f"{OUT}/recipes.json", "w") as f:
        json.dump(recipes, f, indent=1)
    if "--no-render" not in sys.argv:
        # the id list makes the renderer keep the other entries of the folder's catalog.json
        subprocess.run(["swift", "tools/render/render_sprites.swift", f"{OUT}/recipes.json", RENDER_OUT,
                        ",".join(r["id"] for r in recipes)], check=True,
                       env={**os.environ, "DEVELOPER_DIR": "/Applications/Xcode.app/Contents/Developer"})
