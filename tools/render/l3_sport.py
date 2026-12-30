#!/usr/bin/env python3
"""Candidate renders of new SPORT buildings (level 3) for the owner's pick: two stadiums, two sports halls, an outdoor
and an indoor pool. NOT part of recipes.json and nothing is installed into assets/sprites.

    build/l3-candidates/sport/recipes.json   the six recipes
    build/l3-candidates/sport/L3/*.png       rendered sprites (+ .en / .cs sign variants) and catalog.json
    build/l3-candidates/sport/render_sprites_signscale.swift   generated renderer copy (scalable signs)
    build/l3-candidates/sport/sheet.png      all six at the same pixel scale + a row of existing buildings

Usage (repo root; the renderer needs the Bash sandbox DISABLED – inside it ModelIO silently loads empty models):

    python3 tools/render/l3_sport.py                 # recipes + render + sheet
    python3 tools/render/l3_sport.py --only cand-pool-a   # re-render one id, then the sheet
    python3 tools/render/l3_sport.py --no-render     # recipes + sheet from existing renders

Helpers come from make_recipes.py and decorations.py (imported, never modified).
"""
import json
import math
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_recipes import part, box, sign, CAR, CAR_SCALE, COM, SUB, IND, RAC, IND_VAR, PLAZA, LAWN  # noqa: E402
from decorations import cone, ball, tilted                                                      # noqa: E402
from PIL import Image, ImageDraw, ImageFont                                                     # noqa: E402

OUT = "build/l3-candidates/sport"
ORDER = ["cand-stadium-a", "cand-stadium-b", "cand-sporthall-a", "cand-sporthall-b", "cand-pool-a", "cand-pool-b"]

WALL, ROOF, GLASS, GLASS2, ASPHALT = "#e9e6f2", "#4a4a5e", "#7fa7d6", "#9fc3e8", "#5b5e70"
CONCRETE, PLINTH, WHITE, METAL = "#c9c6d6", "#8d89a6", "#f7f7fb", "#b8b8c4"
WATER, WATER_D, TILE = "#6cc3e8", "#2f6ea8", "#eceaf3"
RED, BLUE, YELLOW, ORANGE, TEAL = "#d9534f", "#3f72c4", "#f2b632", "#e8803a", "#1f8a80"

STADIUM = {"sk": "ŠTADIÓN", "en": "STADIUM", "cs": "STADION"}
HALL = {"sk": "ŠPORTOVÁ HALA", "en": "SPORTS HALL", "cs": "SPORTOVNÍ HALA"}
OUTPOOL = {"sk": "KÚPALISKO", "en": "SWIMMING POOL", "cs": "KOUPALIŠTĚ"}
INPOOL = {"sk": "PLAVÁREŇ", "en": "SWIMMING POOL", "cs": "BAZÉN"}


# ───────────────────────── small helpers ─────────────────────────
def b(w, h, d, color, x=0.0, z=0.0, y=0.0, rot=0):
    p = box(round(w, 3), round(h, 3), round(d, 3), color, x=round(x, 3), z=round(z, 3), y=round(y, 3))
    if rot:
        p["rot"] = round(rot, 2)
    return p


def span(x0, x1, z0, z1, h, color, y=0.0):
    return b(x1 - x0, h, z1 - z0, color, x=(x0 + x1) / 2, z=(z0 + z1) / 2, y=y)


def line(x0, z0, x1, z1, color=WHITE, w=0.022, y=0.05, h=0.006):
    """A flat painted line from (x0,z0) to (x1,z1)."""
    dx, dz = x1 - x0, z1 - z0
    return b(math.hypot(dx, dz), h, w, color, x=(x0 + x1) / 2, z=(z0 + z1) / 2, y=y,
             rot=-math.degrees(math.atan2(dz, dx)))


def ring(cx, cz, r, color=WHITE, w=0.022, y=0.05, n=24, a0=0, a1=360):
    ps = []
    for i in range(n):
        t0, t1 = (math.radians(a0 + (a1 - a0) * k / n) for k in (i, i + 1))
        ps.append(line(cx + r * math.cos(t0), cz + r * math.sin(t0), cx + r * math.cos(t1), cz + r * math.sin(t1),
                       color, w, y))
    return ps


def pitch(x0, x1, z0, z1, along="x", stripes=10, y=0.03):
    """Striped grass with touch lines, halfway line, centre circle, penalty and goal boxes. Goals on the `along` ends."""
    ps = [span(x0 - 0.09, x1 + 0.09, z0 - 0.09, z1 + 0.09, 0.012, "#5fa955", y=y)]
    for i in range(stripes):
        c = "#79c466" if i % 2 else "#63ad52"
        if along == "x":
            w = (x1 - x0) / stripes
            ps.append(span(x0 + i * w, x0 + (i + 1) * w, z0, z1, 0.014, c, y=y + 0.006))
        else:
            w = (z1 - z0) / stripes
            ps.append(span(x0, x1, z0 + i * w, z0 + (i + 1) * w, 0.014, c, y=y + 0.006))
    ly = y + 0.021
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    # in pitch coordinates u = along the pitch (from the centre), v = across
    L, W = ((x1 - x0), (z1 - z0)) if along == "x" else ((z1 - z0), (x1 - x0))
    xy = (lambda u, v: (cx + u, cz + v)) if along == "x" else (lambda u, v: (cx + v, cz + u))
    ln = lambda u0, v0, u1, v1: ps.append(line(*xy(u0, v0), *xy(u1, v1), y=ly, w=0.026))
    m = 0.05
    hl, hw = L / 2 - m, W / 2 - m
    ln(-hl, -hw, hl, -hw); ln(-hl, hw, hl, hw); ln(-hl, -hw, -hl, hw); ln(hl, -hw, hl, hw); ln(0, -hw, 0, hw)
    ps += ring(cx, cz, min(W, L) * 0.17, y=ly, w=0.026)
    ps.append(cone(0.03, 0.03, 0.008, WHITE, x=cx, z=cz, y=ly, seg=10))
    for s in (-1, 1):
        for depth, half in ((0.17 * L, 0.29 * W), (0.065 * L, 0.14 * W)):
            u = s * (hl - depth)
            ln(u, -half, u, half); ln(u, -half, s * hl, -half); ln(u, half, s * hl, half)
    return ps


def goal(x, z, face, width=0.46, height=0.2, depth=0.13, y=0.05):
    """A goal on the goal line at (x,z); `face` = direction the mouth looks ('+x', '-x', '+z', '-z')."""
    nx, nz = {"+x": (1, 0), "-x": (-1, 0), "+z": (0, 1), "-z": (0, -1)}[face]
    tx, tz = abs(nz), abs(nx)                                  # direction of the crossbar

    def at(u, v, h, w, d, yy, color=WHITE):                    # u along the bar, v behind the line
        return b(w if tx else d, h, d if tx else w, color, x=x + tx * u - nx * v, z=z + tz * u - nz * v, y=yy)

    hw = width / 2
    ps = [at(s * hw, 0, height, 0.03, 0.03, y) for s in (-1, 1)]
    ps.append(at(0, 0, 0.03, width + 0.03, 0.03, y + height))
    ps += [at(s * hw, depth, height * 0.6, 0.016, 0.016, y, METAL) for s in (-1, 1)]
    ps.append(at(0, depth, 0.016, width, 0.016, y + height * 0.6, METAL))
    for i in range(1, 6):                                       # net strings
        u = -hw + width * i / 6
        ps.append(at(u, depth, height * 0.6, 0.006, 0.006, y, "#dcdbe6"))
        ps.append(at(u, depth / 2, 0.006, 0.006, depth, y + height * 0.8, "#dcdbe6"))
    return ps


def stand(axis, front, outward, a0, a1, rows, colors, sections, step=0.13, rise=0.085, y=0.03, base=0.06):
    """Stepped stand. axis 'x' = rows run along x (the stand is at a z edge); 'front' is the coordinate of the row
    next to the pitch, `outward` ±1 the direction the rows climb, a0..a1 the run along the axis."""
    ps = []
    gap = 0.07
    seg = (a1 - a0 - gap * (sections - 1)) / sections

    def put(u0, u1, v0, v1, h, color, yy):
        lo, hi = sorted((front + outward * v0, front + outward * v1))
        ps.append(span(u0, u1, lo, hi, h, color, y=yy) if axis == "x" else span(lo, hi, u0, u1, h, color, y=yy))

    for r in range(rows):
        h = base + r * rise
        put(a0, a1, r * step, (r + 1) * step, h, CONCRETE, y)
        for s in range(sections):
            u0 = a0 + s * (seg + gap)
            c = colors[s % len(colors)]
            put(u0, u0 + seg, r * step + 0.04, (r + 1) * step - 0.008, 0.045, c, y + h)
    return ps


def flag(x, z, color="Green", scale=0.5, y=0.0):
    return part(RAC + "flag" + color, x=x, z=z, y=y, scale=scale)


def board(text, color, pos, rot=0, text_color="#ffffff", scale=1.0):
    """A sign whose width follows its own text (the Czech / English words are longer or shorter)."""
    s = sign(text, color, text_color=text_color)
    s["pos"] = [round(v, 3) for v in pos]
    if scale != 1.0:
        s["height"] = scale        # a placed sign ignores `height`; renderer() reads a value > 1 as the board's scale
    if rot:
        s["rot"] = rot
    return s


def mast(x, z, h=1.35, aim=45):
    """Floodlight mast: pole + a tilted head with lamps turned to `aim` (yaw, 0 = +z)."""
    ps = [cone(0.04, 0.025, h, METAL, x=x, z=z, seg=6)]
    a = math.radians(aim)
    fx, fz = math.sin(a), math.cos(a)
    ps.append(b(0.3, 0.16, 0.05, ROOF, x=x, z=z, y=h - 0.02, rot=aim))
    for u in (-0.095, 0.0, 0.095):
        for v in (0.0, 0.07):
            ps.append(b(0.07, 0.05, 0.02, "#fff2b0", x=x + u * math.cos(a) + fx * 0.032,
                        z=z - u * math.sin(a) + fz * 0.032, y=h - 0.005 + v, rot=aim))
    return ps


def car(name, x, z, rot=0, y=0.03):
    return part(CAR + name, x=x, z=z, y=y, rot=rot, scale=CAR_SCALE)


def fence_run(x0, z0, x1, z1, y=0.03, h=0.09, color=WHITE, n=None):
    L = math.hypot(x1 - x0, z1 - z0)
    n = n or max(2, int(L / 0.18))
    ps = [line(x0, z0, x1, z1, color, w=0.018, y=y + h - 0.018, h=0.018)]
    for i in range(n + 1):
        t = i / n
        ps.append(b(0.022, h, 0.022, color, x=x0 + (x1 - x0) * t, z=z0 + (z1 - z0) * t, y=y))
    return ps


# ───────────────────────── stadiums ─────────────────────────
def stadium_a():
    ps = [b(3.92, 0.03, 3.92, PLAZA)]
    ps += pitch(-1.04, 1.38, -0.93, 1.09, along="x", stripes=10)
    ps += goal(-0.99, 0.08, "+x", width=0.52, height=0.24) + goal(1.33, 0.08, "-x", width=0.52, height=0.24)
    # two covered stands at the back: -x (runs along z) and -z (runs along x)
    ps += stand("z", -1.22, -1, -1.02, 1.5, 5, [RED, WHITE, RED], 5)
    ps += stand("x", -1.11, -1, -1.04, 1.5, 5, [BLUE, WHITE, BLUE], 5)
    # back walls, posts and roofs over the upper rows
    ps.append(span(-1.95, -1.87, -1.95, 1.5, 0.66, PLINTH, y=0.03))
    ps.append(span(-1.87, 1.5, -1.84, -1.76, 0.66, PLINTH, y=0.03))
    for z in (-1.0, -0.37, 0.26, 0.89, 1.48):
        ps.append(b(0.04, 0.32, 0.04, ROOF, x=-1.84, z=z, y=0.69))
    for x in (-1.02, -0.39, 0.24, 0.87, 1.48):
        ps.append(b(0.04, 0.32, 0.04, ROOF, x=x, z=-1.73, y=0.69))
    ps.append(span(-1.97, -1.5, -1.95, 1.54, 0.06, WALL, y=1.01))
    ps.append(span(-1.5, 1.54, -1.95, -1.39, 0.06, WALL, y=1.01))
    ps.append(span(-1.53, -1.47, -1.39, 1.54, 0.09, RED, y=0.99))
    ps.append(span(-1.47, 1.54, -1.42, -1.36, 0.09, BLUE, y=0.99))
    ps.append(span(-1.95, -1.5, -1.95, -1.5, 0.98, WALL, y=0.03))                # corner tower
    ps.append(span(-1.97, -1.48, -1.97, -1.48, 0.06, ROOF, y=1.07))
    # scoreboard on the inner corner, facing the pitch
    ps.append(b(0.5, 0.28, 0.05, ROOF, x=-1.46, z=-1.46, y=0.62, rot=45))
    for u, c in ((-0.14, "#ffd76a"), (0.14, "#ffd76a"), (0.0, WHITE)):
        ps.append(b(0.08 if u else 0.04, 0.1 if u else 0.03, 0.01, c, x=-1.46 + u * 0.707 + 0.022,
                    z=-1.46 - u * 0.707 + 0.022, y=0.71 if u else 0.74, rot=45))
    # low open stands in front
    low = dict(rows=3, step=0.11, rise=0.045, base=0.03)
    ps += stand("x", 1.24, 1, -1.04, -0.12, colors=[YELLOW, YELLOW], sections=3, **low)
    ps += stand("x", 1.24, 1, 0.86, 1.42, colors=[YELLOW, YELLOW], sections=2, **low)
    ps += stand("z", 1.53, 1, -0.93, 1.09, colors=[YELLOW, YELLOW], sections=4, **low)
    # floodlights in the corners (the front one is short so that it does not cross the pitch)
    ps += mast(-1.82, -1.82, 1.75, 45) + mast(1.76, -1.76, 1.55, 20) + mast(-1.76, 1.76, 1.55, 70)
    ps += mast(1.86, 1.86, 0.5, 45)
    # entrance gate with the sign on the front side
    for x in (-0.06, 0.8):
        ps.append(b(0.12, 0.34, 0.16, WALL, x=x, z=1.74, y=0.03))
        ps.append(b(0.15, 0.04, 0.19, RED, x=x, z=1.74, y=0.37))
    ps.append(span(0.0, 0.74, 1.69, 1.79, 0.05, ROOF, y=0.3))
    ps += [flag(-1.3, 1.82, "Red", 0.45), flag(-1.0, 1.82, "Green", 0.45), flag(1.84, -1.2, "Red", 0.45),
           flag(1.84, -0.9, "Green", 0.45)]
    ps += [part(SUB + "tree-large", x=-1.45, z=1.72, scale=0.75), part(SUB + "tree-small", x=1.84, z=1.45),
           part(SUB + "planter", x=1.25, z=1.8, scale=0.8), car("sedan", -0.55, 1.77, 90)]
    signs = [board(STADIUM, "#b93a36", [0.37, 0.515, 1.83], scale=1.4)]
    return ps, signs


def stadium_b():
    ps = [b(1.96, 0.03, 3.92, PLAZA), span(-0.97, 0.97, -0.9, 1.93, 0.008, LAWN, y=0.028)]
    ps += pitch(-0.22, 0.74, -0.63, 1.67, along="z", stripes=10)
    ps += goal(0.26, -0.58, "+z", width=0.42, height=0.21) + goal(0.26, 1.62, "-z", width=0.42, height=0.21)
    ps += stand("z", -0.36, -1, -0.55, 1.6, 4, [TEAL, WHITE, TEAL], 5, step=0.125)
    ps.append(span(-0.94, -0.86, -0.55, 1.6, 0.52, PLINTH, y=0.03))
    for z in (-0.52, 0.02, 0.55, 1.08, 1.57):
        ps.append(b(0.035, 0.3, 0.035, ROOF, x=-0.84, z=z, y=0.55))
    ps.append(span(-0.97, -0.57, -0.62, 1.67, 0.055, WALL, y=0.85))
    ps.append(span(-0.59, -0.54, -0.62, 1.67, 0.085, TEAL, y=0.83))
    # fences on the other sides
    ps += fence_run(0.92, -0.8, 0.92, 1.88) + fence_run(-0.34, 1.88, 0.92, 1.88)
    # team benches on the far touch line
    for z in (0.1, 0.95):
        ps.append(b(0.09, 0.05, 0.26, YELLOW, x=0.85, z=z, y=0.03))
    # club house at the back
    ps.append(span(-0.86, 0.52, -1.82, -1.08, 0.42, WALL, y=0.03))
    ps.append(tilted(b(1.46, 0.05, 0.46, "#b0503f", x=-0.17, z=-1.64, y=0.5), pitch=-24))
    ps.append(tilted(b(1.46, 0.05, 0.46, "#b0503f", x=-0.17, z=-1.26, y=0.5), pitch=24))
    for i in range(3):                                                          # gable fill, kept under the roof
        half = 0.22 - i * 0.07
        ps.append(span(-0.855, 0.515, -1.45 - half, -1.45 + half, 0.035, WALL, y=0.45 + i * 0.035))
    ps.append(b(0.17, 0.27, 0.015, TEAL, x=-0.5, z=-1.072, y=0.03))
    for x in (-0.14, 0.14, 0.38):
        ps.append(b(0.15, 0.12, 0.012, GLASS, x=x, z=-1.074, y=0.14))
    for z in (-1.6, -1.3):
        ps.append(b(0.012, 0.12, 0.16, GLASS, x=0.526, z=z, y=0.14))
    ps += mast(-0.84, -0.84, 1.35, 45) + mast(-0.84, 1.84, 1.2, 45)
    ps += [flag(0.72, -1.2, "Green", 0.5), flag(0.72, -1.45, "Red", 0.5),
           part(SUB + "tree-large", x=0.74, z=-1.76), part(SUB + "tree-small", x=0.82, z=-0.92),
           part(SUB + "planter", x=-0.55, z=-0.92, scale=0.7)]
    signs = [board(STADIUM, TEAL, [-0.12, 0.41, -1.04])]
    return ps, signs


# ───────────────────────── sports halls ─────────────────────────
def barrel(cx, half_w, z0, z1, base, rise, color, segs=12, t=0.05):
    """Barrel roof (axis along z) from tilted boxes."""
    ps = []
    pts = [(cx - half_w * math.cos(math.pi * i / segs), base + rise * math.sin(math.pi * i / segs)) for i in range(segs + 1)]
    for (xa, ya), (xb, yb) in zip(pts, pts[1:]):
        L = math.hypot(xb - xa, yb - ya)
        ang = math.degrees(math.atan2(yb - ya, xb - xa))
        ps.append(tilted(b(L + 0.012, t, z1 - z0, color, x=(xa + xb) / 2, z=(z0 + z1) / 2, y=(ya + yb) / 2 - 0.006),
                         roll=round(ang, 2)))
    return ps


def gable_fill(cx, half_w, z, base, rise, color, depth=0.04, n=14):
    ps = []
    for i in range(n):
        h = rise / n
        w = half_w * math.sqrt(max(0.0, 1 - ((i + 0.5) / n) ** 2))
        ps.append({**span(cx - w, cx + w, z - depth / 2, z + depth / 2, h + 0.002, color, y=base + i * h), "chamfer": 0})
    return ps


def hoop(x, z, face):
    """Basketball hoop; face = +1 the board looks to +z, -1 to -z."""
    ps = [b(0.03, 0.34, 0.03, ROOF, x=x, z=z, y=0.03),
          b(0.22, 0.14, 0.02, WHITE, x=x, z=z + face * 0.035, y=0.3),
          b(0.08, 0.055, 0.006, RED, x=x, z=z + face * 0.048, y=0.33)]
    ps += ring(x, z + face * 0.1, 0.048, ORANGE, w=0.016, y=0.325, n=10)
    return ps


def sporthall_a():
    ps = [b(1.96, 0.03, 1.96, PLAZA)]
    cx, hw, z0, z1 = -0.33, 0.6, -0.92, 0.42
    wall, rise = 0.42, 0.4
    ps.append(span(cx - hw, cx + hw, z0, z1, wall, WALL, y=0.03))
    ps.append(span(cx - hw - 0.01, cx + hw + 0.01, z0 - 0.01, z1 + 0.01, 0.07, PLINTH, y=0.03))
    base = 0.03 + wall
    ps += barrel(cx, hw + 0.02, z0 - 0.05, z1 + 0.05, base, rise, "#3f72c4")
    ps += gable_fill(cx, hw - 0.01, z1 - 0.01, base, rise - 0.015, WALL)
    ps += gable_fill(cx, hw - 0.01, z0 + 0.03, base, rise - 0.015, WALL)
    # glazed front: arch window above the sign, glass doors below
    ps += gable_fill(cx, hw * 0.62, z1 + 0.008, base + 0.085, rise * 0.62, GLASS2, depth=0.012)
    for dx in (-0.2, 0.0, 0.2):
        ps.append(b(0.018, rise * 0.56, 0.008, WHITE, x=cx + dx, z=z1 + 0.018, y=base + 0.085))
    ps.append(b(0.34, 0.26, 0.012, "#5d86b8", x=cx, z=z1 + 0.012, y=0.03))
    ps.append(b(0.016, 0.26, 0.008, WHITE, x=cx, z=z1 + 0.022, y=0.03))
    for s in (-1, 1):
        ps.append(b(0.27, 0.22, 0.012, GLASS, x=cx + s * 0.39, z=z1 + 0.012, y=0.12))
        ps.append(b(0.016, 0.22, 0.008, WHITE, x=cx + s * 0.39, z=z1 + 0.022, y=0.12))
    ps.append(b(0.5, 0.035, 0.16, ROOF, x=cx, z=z1 + 0.08, y=0.3))
    for z in (-0.68, -0.38, -0.08, 0.22):
        ps.append(b(0.012, 0.2, 0.18, GLASS, x=cx + hw + 0.008, z=z, y=0.18))
    # basketball court on the +x side
    ps.append(span(0.4, 0.96, -0.72, 0.86, 0.012, "#d9774f", y=0.028))
    x0, x1, a, c = 0.44, 0.92, -0.68, 0.82
    ly = 0.04
    for p0, p1 in (((x0, a), (x1, a)), ((x0, c), (x1, c)), ((x0, a), (x0, c)), ((x1, a), (x1, c)),
                   ((x0, 0.07), (x1, 0.07))):
        ps.append(line(*p0, *p1, y=ly))
    mx = (x0 + x1) / 2
    ps += ring(mx, 0.07, 0.1, y=ly, n=16)
    ps += ring(mx, a, 0.18, y=ly, n=12, a0=0, a1=180) + ring(mx, c, 0.18, y=ly, n=12, a0=180, a1=360)
    ps += hoop(mx, a - 0.02, 1) + hoop(mx, c + 0.04, -1)
    ps.append(ball(0.04, ORANGE, x=0.58, z=0.3, y=0.04, seg=12))
    ps += [part(SUB + "tree-large", x=-0.83, z=0.76, scale=0.8), part(SUB + "planter", x=0.13, z=0.83, scale=0.75),
           part(SUB + "tree-small", x=0.8, z=-0.87)]
    signs = [board(HALL, "#c2410c", [cx, 0.43, z1 + 0.06])]
    return ps, signs


def sporthall_b():
    ps = [b(1.96, 0.03, 1.96, PLAZA)]
    # a long brick-coloured gabled hall from the Industrial kit
    ps.append(part(IND + "building-h", x=-0.22, z=-0.36, y=0.03, scale=0.96, texture=IND_VAR % "a", center=True))
    # tennis court along the front
    ps.append(span(-0.93, 0.66, 0.38, 0.94, 0.012, "#4f9a5c", y=0.028))
    ps.append(span(-0.84, 0.57, 0.44, 0.88, 0.014, "#3f72c4", y=0.03))
    ly = 0.045
    for p0, p1 in (((-0.82, 0.46), (0.55, 0.46)), ((-0.82, 0.86), (0.55, 0.86)), ((-0.82, 0.46), (-0.82, 0.86)),
                   ((0.55, 0.46), (0.55, 0.86)), ((-0.49, 0.46), (-0.49, 0.86)), ((0.22, 0.46), (0.22, 0.86)),
                   ((-0.49, 0.66), (0.22, 0.66))):
        ps.append(line(*p0, *p1, y=ly, w=0.018))
    ps.append(b(0.018, 0.07, 0.5, "#eeeef5", x=-0.135, z=0.66, y=0.045))
    for z in (0.4, 0.92):
        ps.append(b(0.025, 0.11, 0.025, ROOF, x=-0.135, z=z, y=0.03))
    ps.append(ball(0.028, "#d7ee4a", x=0.3, z=0.72, y=0.045, seg=10))
    # the landmark: a giant basketball on a plinth at the front right corner
    ps.append(cone(0.14, 0.11, 0.16, PLINTH, x=0.77, z=0.66, y=0.03, seg=8))
    bx, bz, r, by = 0.77, 0.66, 0.17, 0.17
    ps.append(ball(r, ORANGE, x=bx, z=bz, y=by, seg=20))
    seam = "#4a3328"
    ps += ring(bx, bz, r + 0.001, seam, w=0.014, y=by + r - 0.004, n=28)
    for yaw in (45.0, -45.0):
        a = math.radians(yaw)
        for i in range(28):
            t = 2 * math.pi * (i + 0.5) / 28
            h = r * math.cos(t)
            u = r * math.sin(t)
            slope = math.degrees(math.atan2(-math.sin(t), math.cos(t)))
            p = b(2 * math.pi * r / 28 + 0.006, 0.01, 0.014, seam, x=bx + u * math.cos(a), z=bz - u * math.sin(a),
                  y=by + r + h - 0.005, rot=yaw)
            ps.append(tilted(p, roll=round(slope, 1)))
    ps += [part(SUB + "tree-large", x=-0.82, z=-0.84, scale=0.85), part(SUB + "tree-large", x=0.8, z=-0.8, scale=0.85),
           part(SUB + "planter", x=0.76, z=0.18, scale=0.8), car("sedan", 0.72, -0.2, 0),
           flag(0.9, -0.5, "Red", 0.45)]
    # glazed entrance with a canopy and tall windows on the front
    ps.append(b(0.3, 0.25, 0.03, "#5d86b8", x=-0.2, z=0.265, y=0.03))
    ps.append(b(0.016, 0.25, 0.008, WHITE, x=-0.2, z=0.284, y=0.03))
    ps.append(b(0.42, 0.035, 0.13, "#1d4e89", x=-0.2, z=0.31, y=0.29))
    for x in (-0.66, -0.49, 0.09, 0.26):
        ps.append(b(0.11, 0.2, 0.03, GLASS2, x=x, z=0.255, y=0.1))
    signs = [board(HALL, "#1d4e89", [-0.17, 0.43, 0.3])]
    return ps, signs


# ───────────────────────── pools ─────────────────────────
def basin(x0, x1, z0, z1, lanes=0, y=0.03, rim=0.045, along="x"):
    """A raised pool: white coping around a water box, lane ropes and dark lane lines on the water."""
    ps = [span(x0, x1, z0, z1, 0.022, "#6cc3e8", y=y)]
    ps += [span(x0 - rim, x1 + rim, z0 - rim, z0, 0.05, WHITE, y=y), span(x0 - rim, x1 + rim, z1, z1 + rim, 0.05, WHITE, y=y),
           span(x0 - rim, x0, z0, z1, 0.05, WHITE, y=y), span(x1, x1 + rim, z0, z1, 0.05, WHITE, y=y)]
    top = y + 0.022
    for i in range(1, lanes):                                   # red / white lane ropes
        t = i / lanes
        n = 12
        for k in range(n):
            c = RED if k % 2 == 0 else WHITE
            if along == "x":
                z = z0 + (z1 - z0) * t
                ps.append(span(x0 + (x1 - x0) * k / n, x0 + (x1 - x0) * (k + 1) / n, z - 0.01, z + 0.01, 0.012, c, y=top))
            else:
                x = x0 + (x1 - x0) * t
                ps.append(span(x - 0.01, x + 0.01, z0 + (z1 - z0) * k / n, z0 + (z1 - z0) * (k + 1) / n, 0.012, c, y=top))
    for i in range(lanes):                                      # lane lines on the bottom
        t = (i + 0.5) / lanes
        if along == "x":
            z = z0 + (z1 - z0) * t
            ps.append(line(x0 + 0.1, z, x1 - 0.1, z, WATER_D, w=0.028, y=top, h=0.004))
        else:
            x = x0 + (x1 - x0) * t
            ps.append(line(x, z0 + 0.1, x, z1 - 0.1, WATER_D, w=0.028, y=top, h=0.004))
    return ps


def lounger(x, z, color, rot=0):
    a = math.radians(rot)
    fx, fz = math.sin(a), math.cos(a)                           # head end is towards -f
    ps = [b(0.09, 0.025, 0.17, color, x=x, z=z, y=0.065, rot=rot),
          b(0.075, 0.035, 0.14, ROOF, x=x, z=z, y=0.03, rot=rot)]
    hx, hz = x - fx * 0.11, z - fz * 0.11
    back = tilted(b(0.09, 0.025, 0.1, color, x=hx, z=hz, y=0.105, rot=rot), pitch=40)
    ps.append(back)
    return ps


def pool_a():
    ps = [b(1.96, 0.03, 1.96, "#e6dcc4"), span(-0.98, -0.5, 0.5, 0.98, 0.008, LAWN, y=0.028),
          span(0.62, 0.98, -0.5, -0.18, 0.008, LAWN, y=0.028)]
    ps += basin(-0.46, 0.66, -0.06, 0.78, lanes=4, along="x")
    # round paddling pool with a little fountain
    px, pz = -0.66, 0.16
    ps.append(cone(0.19, 0.19, 0.022, "#6cc3e8", x=px, z=pz, y=0.03, seg=20))
    ps += ring(px, pz, 0.2, WHITE, w=0.045, y=0.035, n=20)
    ps.append(cone(0.025, 0.015, 0.1, WHITE, x=px, z=pz, y=0.052, seg=8))
    ps.append(ball(0.035, "#cdeefc", x=px, z=pz, y=0.14, seg=8))
    # changing rooms at the back
    ps.append(span(-0.3, 0.9, -0.92, -0.58, 0.32, WALL, y=0.03))
    ps.append(span(-0.34, 0.94, -0.96, -0.52, 0.055, "#d9534f", y=0.35))
    for i, c in enumerate((BLUE, YELLOW, RED, TEAL)):
        x = -0.16 + i * 0.26
        ps.append(b(0.13, 0.22, 0.012, c, x=x, z=-0.574, y=0.03))
        ps.append(b(0.02, 0.02, 0.008, WHITE, x=x + 0.035, z=-0.564, y=0.13))
    ps.append(b(0.012, 0.11, 0.18, GLASS, x=0.906, z=-0.75, y=0.15))
    # water slide: tower at the back-left, chute down into the big pool
    tx, tz, H = -0.68, -0.66, 0.62
    for dx in (-0.12, 0.12):
        for dz in (-0.12, 0.12):
            ps.append(b(0.04, H, 0.04, METAL, x=tx + dx, z=tz + dz, y=0.03))
    ps.append(b(0.32, 0.04, 0.32, ROOF, x=tx, z=tz, y=0.03 + H))
    for i in range(6):                                          # ladder on the -x side
        ps.append(b(0.02, 0.015, 0.14, ROOF, x=tx - 0.16 - (5 - i) * 0.022, z=tz, y=0.1 + i * 0.1))
    for dx in (-0.13, 0.13):
        for dz in (-0.13, 0.13):
            ps.append(b(0.022, 0.2, 0.022, WHITE, x=tx + dx, z=tz + dz, y=0.07 + H))
    ps.append(cone(0.26, 0.02, 0.16, RED, x=tx, z=tz, y=0.26 + H, seg=4, rot=45))
    path = [(-0.57, 0.66, -0.56), (-0.42, 0.56, -0.45), (-0.33, 0.43, -0.31), (-0.29, 0.3, -0.16),
            (-0.26, 0.18, -0.02), (-0.22, 0.11, 0.11), (-0.17, 0.085, 0.23)]
    for (xa, ya, za), (xb, yb, zb) in zip(path, path[1:]):
        dx, dy, dz = xb - xa, yb - ya, zb - za
        run = math.hypot(dx, dz)
        yaw = math.degrees(math.atan2(dx, dz))                  # local +z along the chute
        pitch_ = math.degrees(math.atan2(-dy, run))             # positive pitch leans +z down
        L = math.hypot(run, dy) + 0.035
        a = math.radians(yaw)
        mx, my, mz = (xa + xb) / 2, (ya + yb) / 2, (za + zb) / 2
        for off, w, h, c, up in ((0, 0.15, 0.028, YELLOW, 0), (-0.078, 0.028, 0.075, ORANGE, 0),
                                 (0.078, 0.028, 0.075, ORANGE, 0)):
            p = b(w, h, L, c, x=mx + off * math.cos(a), z=mz - off * math.sin(a), y=my + up, rot=yaw)
            ps.append(tilted(p, pitch=round(pitch_, 1)))
    ps.append(b(0.035, 0.4, 0.035, METAL, x=-0.34, z=-0.31, y=0.03))
    # sun loungers, parasols, greenery
    for i, c in enumerate((RED, BLUE, YELLOW)):
        ps += lounger(0.83, 0.16 + i * 0.22, c, rot=-90)
    for i, c in enumerate((TEAL, RED)):
        ps += lounger(-0.78 + i * 0.16, 0.55, c, rot=0)
    ps += [part(COM + "detail-parasol-a", x=-0.7, z=0.76, y=0.03, scale=0.75),
           part(COM + "detail-parasol-b", x=0.8, z=-0.08, y=0.03, scale=0.75),
           part(SUB + "tree-large", x=0.82, z=-0.33, scale=0.7), part(SUB + "tree-small", x=-0.86, z=0.86)]
    ps.append(ball(0.05, RED, x=0.55, z=0.2, y=0.035, seg=12))
    ps += ring(0.3, 0.55, 0.055, ORANGE, w=0.035, y=0.055, n=12)     # swim ring
    for x in (0.02, 0.1):                                             # ladder
        ps.append(b(0.016, 0.1, 0.016, METAL, x=x + 0.43, z=0.82, y=0.03))
    signs = [board(OUTPOOL, "#1668a8", [0.38, 0.47, -0.54])]
    return ps, signs


def pool_b():
    ps = [b(1.96, 0.03, 1.96, PLAZA), span(-0.92, 0.82, -0.92, 0.72, 0.02, TILE, y=0.03)]
    ps += basin(-0.64, 0.6, -0.55, 0.45, lanes=5, along="x", y=0.045)
    for i in range(5):                                          # starting blocks
        z = -0.55 + (i + 0.5) * 0.2
        ps.append(b(0.07, 0.06, 0.09, ROOF, x=-0.74, z=z, y=0.05))
        ps.append(b(0.08, 0.02, 0.095, YELLOW, x=-0.735, z=z, y=0.11))
    # solid back walls (-x and -z) with high windows
    ps.append(span(-0.94, -0.86, -0.94, 0.76, 0.66, WALL, y=0.03))
    ps.append(span(-0.86, 0.86, -0.94, -0.86, 0.66, WALL, y=0.03))
    for z in (-0.58, -0.2, 0.18, 0.56):
        ps.append(b(0.012, 0.28, 0.24, GLASS2, x=-0.854, z=z, y=0.27))
    for x in (-0.56, -0.18, 0.2, 0.58):
        ps.append(b(0.24, 0.28, 0.012, GLASS2, x=x, z=-0.854, y=0.27))
    # glass fronts (+z and +x): a low sill, thin mullions, a transom and a top beam
    H = 0.66
    ps.append(span(-0.94, 0.9, 0.72, 0.78, 0.1, PLINTH, y=0.03))
    ps.append(span(0.84, 0.9, -0.94, 0.72, 0.1, PLINTH, y=0.03))
    for x in (-0.91, -0.47, -0.03, 0.41):
        ps.append(b(0.035, H, 0.035, WHITE, x=x, z=0.75, y=0.03))
    for z in (-0.91, -0.5, -0.09, 0.32):
        ps.append(b(0.035, H, 0.035, WHITE, x=0.87, z=z, y=0.03))
    ps.append(b(0.05, H, 0.05, WHITE, x=0.87, z=0.75, y=0.03))
    gy, gh = 0.03 + H * 0.55, H * 0.45                          # solid glazing in the upper part of the +x face
    zs = (-0.91, -0.5, -0.09, 0.32, 0.75)                       # +x face only: panels on +z too hid the water
    for i, (a0, a1) in enumerate(zip(zs, zs[1:])):
        ps.append(span(0.86, 0.875, a0, a1, gh, "#bfe0f7" if i % 2 == 0 else "#9fc3e8", y=gy))
    ps.append(span(0.855, 0.885, -0.94, 0.75, 0.022, WHITE, y=gy - 0.011))
    top = 0.03 + H
    ps.append(span(-0.96, 0.92, 0.71, 0.8, 0.09, ROOF, y=top))
    ps.append(span(0.83, 0.92, -0.96, 0.71, 0.09, ROOF, y=top))
    # roof: solid strips at the back, open glazed frame over the water
    ps.append(span(-0.96, 0.83, -0.96, -0.6, 0.09, "#3f9fbf", y=top))
    ps.append(span(-0.96, -0.66, -0.6, 0.71, 0.09, "#3f9fbf", y=top))
    for x in (-0.3, 0.08, 0.46):
        ps.append(span(x - 0.012, x + 0.012, -0.6, 0.71, 0.03, GLASS2, y=top + 0.04))
    ps.append(span(-0.66, 0.83, 0.04, 0.065, 0.03, GLASS2, y=top + 0.035))
    for x in (-0.55, -0.1, 0.35):                               # roof units on the back strip
        ps.append(b(0.22, 0.07, 0.16, METAL, x=x, z=-0.78, y=top + 0.09))
    # entrance block with glass doors on the front right
    ps.append(span(0.45, 0.9, 0.74, 0.88, 0.34, WALL, y=0.03))
    ps.append(b(0.24, 0.24, 0.012, "#5d86b8", x=0.675, z=0.884, y=0.03))
    ps.append(b(0.014, 0.24, 0.008, WHITE, x=0.675, z=0.894, y=0.03))
    ps.append(span(0.42, 0.93, 0.72, 0.95, 0.045, "#1668a8", y=0.37))
    ps += [part(SUB + "planter", x=-0.68, z=0.88, scale=0.7), part(SUB + "planter", x=-0.2, z=0.88, scale=0.7)]
    ps.append(ball(0.05, RED, x=0.3, z=0.2, y=0.06, seg=12))
    ps += ring(-0.25, -0.22, 0.055, ORANGE, w=0.035, y=0.08, n=12)
    signs = [board(INPOOL, "#1668a8", [-0.22, top + 0.045, 0.83])]
    return ps, signs


CANDS = {
    "cand-stadium-a": (stadium_a, [4, 4], "Futbalový štadión", "Football Stadium", "Fotbalový stadion", "A Štadión 4×4"),
    "cand-stadium-b": (stadium_b, [2, 4], "Futbalový štadión", "Football Stadium", "Fotbalový stadion", "B Malé ihrisko 2×4"),
    "cand-sporthall-a": (sporthall_a, [2, 2], "Športová hala", "Sports Hall", "Sportovní hala", "A Oblúková hala"),
    "cand-sporthall-b": (sporthall_b, [2, 2], "Športová hala", "Sports Hall", "Sportovní hala", "B Hala s kurtom"),
    "cand-pool-a": (pool_a, [2, 2], "Kúpalisko", "Swimming Pool", "Koupaliště", "A Kúpalisko"),
    "cand-pool-b": (pool_b, [2, 2], "Plaváreň", "Swimming Pool", "Bazén", "B Plaváreň"),
}


def recipes():
    out = []
    for rid in ORDER:
        build, fp, sk, en, cs, label = CANDS[rid]
        parts, signs = build()
        out.append({"id": rid, "level": 3, "kind": "building", "nameSK": sk, "nameEN": en, "nameCS": cs,
                    "footprint": fp, "parts": parts, "signs": signs, "label": label})
    return out


def renderer():
    """The shared renderer draws every sign at one fixed size. For a larger board a patched COPY is written into the
    build folder (the original is not touched); shipping such a sign needs the same line in render_sprites.swift."""
    src = open("tools/render/render_sprites.swift", encoding="utf-8").read()
    mark = "    node.eulerAngles.y = CGFloat((s.rot ?? 0) * .pi / 180)\n    return node\n"
    assert src.count(mark) == 1, "makeSign changed – update the patch"
    patch = mark.replace("    return node\n", "    if s.pos != nil, let k = s.height, k > 1 { node.scale = SCNVector3(k, k, 1) }\n    return node\n")
    path = f"{OUT}/render_sprites_signscale.swift"
    open(path, "w", encoding="utf-8").write(src.replace(mark, patch))
    return path


def sheet():
    cat = {e["id"]: e for e in json.load(open(f"{OUT}/catalog.json"))}
    try:
        font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 18)
        big = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Bold.ttf", 26)
    except OSError:
        font = big = ImageFont.load_default()
    cand = lambda i: (f"{OUT}/{cat[i]['file']}", CANDS[i][5])
    rows = [("Štadióny", [cand(i) for i in ORDER[:2]]),
            ("Športové haly", [cand(i) for i in ORDER[2:4]]),
            ("Kúpalisko a plaváreň", [cand(i) for i in ORDER[4:]]),
            ("MIERKA – existujúce budovy (rovnaká mierka)",
             [("assets/sprites/L1/l1-house-a-0.png", "dom (L1, 1×1)"), ("assets/sprites/L3/l3-police.png", "polícia"),
              ("assets/sprites/L3/l3-hospital.png", "nemocnica"),
              ("assets/sprites/L3/l3-shopping-centre.png", "nákupné centrum")])]
    loaded = [(t, [(Image.open(p).convert("RGBA"), lab) for p, lab in items]) for t, items in rows]
    W = max(sum(i.width + 30 for i, _ in ims) + 30 for _, ims in loaded)
    H = sum(max(i.height for i, _ in ims) + 90 for _, ims in loaded) + 20
    img = Image.new("RGBA", (W, H), (236, 240, 232, 255))
    d = ImageDraw.Draw(img)
    y = 10
    for title, ims in loaded:
        d.text((20, y), title, fill=(30, 30, 30), font=big)
        y += 45
        h = max(i.height for i, _ in ims)
        x = 30
        for im, lab in ims:
            img.alpha_composite(im, (x, y + h - im.height))
            d.text((x, y + h + 6), lab, fill=(40, 40, 40), font=font)
            x += im.width + 30
        y += h + 45
    img.convert("RGB").save(f"{OUT}/sheet.png")
    print(f"{OUT}/sheet.png", img.size)


def main():
    args = sys.argv[1:]
    only = args[args.index("--only") + 1] if "--only" in args else None
    os.makedirs(OUT, exist_ok=True)
    rc = recipes()
    json.dump(rc, open(f"{OUT}/recipes.json", "w"), indent=1, ensure_ascii=False)
    print(f"{OUT}/recipes.json", len(rc), "recipes")
    if "--no-render" not in args:
        cmd = ["swift", renderer(), f"{OUT}/recipes.json", OUT] + ([only] if only else [])
        env = {**os.environ, "DEVELOPER_DIR": "/Applications/Xcode.app/Contents/Developer"}
        subprocess.run(cmd, check=True, env=env)
    sheet()


if __name__ == "__main__":
    main()
