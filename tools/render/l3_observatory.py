#!/usr/bin/env python3
"""Candidate render of a new level-3 building, the observatory, for the owner's pick.

NOT part of recipes.json – nothing is installed into assets/sprites.

    build/l3-candidates/observatory/recipes.json   the recipe
    build/l3-candidates/observatory/obj/           generated solids (dome, telescope, rings, stars …)
    build/l3-candidates/observatory/L3/            the rendered sprites (sk, .en, .cs) + catalog.json

Usage (repo root; the renderer needs the Bash sandbox DISABLED – inside it ModelIO silently loads empty models):

    python3 tools/render/l3_observatory.py               # recipes + render
    python3 tools/render/l3_observatory.py --no-render   # recipes only
"""
import hashlib
import json
import math
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_recipes import part, box, sign, HOL, SUB   # noqa: E402

OUT = "build/l3-candidates/observatory"
SPC = "Space Kit/Models/OBJ format/"

PLAZA, WALL, ROOF, GLASS, LAWN = "#d8d5e3", "#e9e6f2", "#4a4a5e", "#7fa7d6", "#7cc26a"
NIGHT, NIGHT2, RIB = "#2b3a80", "#34479a", "#1c2757"        # midnight blue of the domes
GOLD = "#e8b84a"                                            # the one golden accent
IVORY, TRIM, DARK, INSIDE, WARM = "#f7f4ec", "#8d89a6", "#33344a", "#141830", "#ffd98a"
STONE, WHITE = "#bdb9c9", "#ffffff"


# ───────────────────────── vector helpers ─────────────────────────
def add_(a, b): return [a[i] + b[i] for i in range(3)]
def sub(a, b): return [a[i] - b[i] for i in range(3)]
def mul(a, k): return [c * k for c in a]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
def cr(a, b): return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
def unit(a): return mul(a, 1 / (math.sqrt(dot(a, a)) or 1.0))


# ───────────────────────── generated meshes ─────────────────────────
def mesh(faces, color):
    """faces = [(vertex loop, outward direction)] → one OBJ + MTL, flat shaded; every face is wound to look along
    its outward direction (the renderer culls back faces). Returns a recipe part."""
    key = hashlib.md5(json.dumps([faces, color]).encode()).hexdigest()[:10]
    base = f"{OUT}/obj/m{key}"
    os.makedirs(f"{OUT}/obj", exist_ok=True)
    v, vn, fl = [], [], []
    for loop, out in faces:
        n = [0.0, 0.0, 0.0]                                   # Newell normal
        for a, b in zip(loop, loop[1:] + loop[:1]):
            n[0] += (a[1] - b[1]) * (a[2] + b[2])
            n[1] += (a[2] - b[2]) * (a[0] + b[0])
            n[2] += (a[0] - b[0]) * (a[1] + b[1])
        if dot(n, n) < 1e-14:
            continue
        n = unit(n)
        if dot(n, out) < 0:
            loop, n = loop[::-1], mul(n, -1)
        vn.append("vn %.5f %.5f %.5f" % tuple(n))
        idx = []
        for p in loop:
            v.append("v %.5f %.5f %.5f" % tuple(p))
            idx.append(f"{len(v)}//{len(vn)}")
        fl += [f"f {idx[0]} {idx[i]} {idx[i + 1]}" for i in range(1, len(idx) - 1)]
    rgb = [int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    name = os.path.basename(base)
    with open(base + ".mtl", "w") as m:
        m.write("newmtl m%s\nKd %.5f %.5f %.5f\n" % (key, *rgb))
    with open(base + ".obj", "w") as o:
        o.write(f"mtllib {name}.mtl\ng solid\nusemtl m{key}\n" + "\n".join(v + vn + fl) + "\n")
    return {"src": "@" + base, "pos": [0, 0, 0]}


def frustum(p0, p1, r0, r1, color, seg=16, caps=True):
    """A (cut) cone between any two points."""
    d = unit(sub(p1, p0))
    a = unit(cr(d, [0, 1, 0] if abs(d[1]) < 0.95 else [1, 0, 0]))
    b = cr(d, a)

    def ring(c, r):
        return [add_(c, add_(mul(a, r * math.cos(2 * math.pi * i / seg)), mul(b, r * math.sin(2 * math.pi * i / seg))))
                for i in range(seg)]
    lo, hi = ring(p0, r0), ring(p1, r1)
    faces = []
    for i in range(seg):
        j = (i + 1) % seg
        th = 2 * math.pi * (i + 0.5) / seg
        faces.append(([lo[i], lo[j], hi[j], hi[i]], add_(mul(a, math.cos(th)), mul(b, math.sin(th)))))
    if caps:
        faces += [(lo, mul(d, -1)), (hi, d)]
    return mesh(faces, color)


def tube(path, r, color, seg=6, closed=False):
    """A thin round bar swept along a polyline (ribs, rails, rings)."""
    n = len(path)
    rings = []
    ref = None
    for i, p in enumerate(path):
        prev = path[i - 1] if (i or closed) else p
        nxt = path[(i + 1) % n] if (i < n - 1 or closed) else p
        t = unit(sub(nxt, prev))
        if ref is None:
            ref = [0, 1, 0] if abs(t[1]) < 0.9 else [1, 0, 0]
        a = unit(cr(t, ref))
        b = cr(t, a)
        ref = cr(a, t)
        rings.append([add_(p, add_(mul(a, r * math.cos(2 * math.pi * k / seg)), mul(b, r * math.sin(2 * math.pi * k / seg))))
                      for k in range(seg)])
    faces = []
    for i in range(n if closed else n - 1):
        j = (i + 1) % n
        mid = mul(add_(path[i], path[j]), 0.5)
        for k in range(seg):
            quad = [rings[i][k], rings[i][(k + 1) % seg], rings[j][(k + 1) % seg], rings[j][k]]
            c = mul([sum(q[x] for q in quad) for x in range(3)], 0.25)
            faces.append((quad, sub(c, mid)))
    return mesh(faces, color)


def circle(c, r, n=32, tilt=0.0):
    """Horizontal circle around c, optionally tilted by `tilt` degrees about the screen-horizontal axis."""
    u, w = unit([1, 0, -1]), unit([1, 0, 1])
    t = math.radians(tilt)
    w = [w[0] * math.cos(t), math.sin(t), w[2] * math.cos(t)]
    return [add_(c, add_(mul(u, r * math.cos(2 * math.pi * i / n)), mul(w, r * math.sin(2 * math.pi * i / n))))
            for i in range(n)]


def star(centre, normal, r, color=GOLD, points=5, inner=0.45, spin=0.0):
    """A flat star lying on a surface with the given outward normal."""
    n = unit(normal)
    up = sub([0, 1, 0], mul(n, n[1]))
    up = unit(up) if dot(up, up) > 1e-6 else [0, 0, -1]
    side = cr(up, n)
    pts = []
    for i in range(points * 2):
        a = math.radians(spin) + math.pi * i / points
        rr = r if i % 2 == 0 else r * inner
        pts.append(add_(centre, add_(mul(side, rr * math.sin(a)), mul(up, rr * math.cos(a)))))
    return mesh([([centre, pts[i], pts[(i + 1) % len(pts)]], n) for i in range(len(pts))], color)


def clip(poly, k, keep):
    """Sutherland–Hodgman: the part of `poly` where keep * (p[axis] - value) >= 0, k = (axis, value)."""
    ax, val = k
    out = []
    for a, b in zip(poly, poly[1:] + poly[:1]):
        fa, fb = keep * (a[ax] - val), keep * (b[ax] - val)
        if fa >= 0:
            out.append(a)
        if fa * fb < 0:
            t = fa / (fa - fb)
            out.append([a[i] + (b[i] - a[i]) * t for i in range(3)])
    return out


# ───────────────────────── dome + telescope (one unit, one yaw: they can turn together later) ─────────────────────────
def dome_and_telescope(centre, R, yaw, elev=40.0, slit=0.34, telescope=True):
    """`centre` = middle of the dome's base circle; yaw 0 = the slit and the telescope look towards +z, positive yaw
    turns them towards +x. All geometry is built in world coordinates."""
    cy, sy = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))

    def W(p):     # local (x right, y up, z = viewing direction of the slit) → world
        return [centre[0] + p[0] * cy + p[2] * sy, centre[1] + p[1], centre[2] - p[0] * sy + p[2] * cy]

    def D(v):
        return [v[0] * cy + v[2] * sy, v[1], -v[0] * sy + v[2] * cy]

    def sph(lat, lon, r=R):     # lon 0 = +z local
        return [r * math.cos(lat) * math.sin(lon), r * math.sin(lat), r * math.cos(lat) * math.cos(lon)]

    NLON, NLAT, back = 24, 7, -0.22 * R
    half = slit / 2
    shades = {0: [], 1: []}
    inner = []
    for i in range(NLAT):
        a0, a1 = math.pi / 2 * i / NLAT, math.pi / 2 * (i + 1) / NLAT
        for j in range(NLON):
            o0, o1 = 2 * math.pi * j / NLON, 2 * math.pi * (j + 1) / NLON
            quad = [sph(a0, o0), sph(a0, o1), sph(a1, o1), sph(a1, o0)]
            if i == NLAT - 1:
                quad = quad[:3]
            pieces = [clip(quad, (0, half), 1), clip(quad, (0, -half), -1),
                      clip(clip(clip(quad, (0, half), -1), (0, -half), 1), (2, back), -1)]
            for pc in pieces:
                if len(pc) < 3:
                    continue
                c = [sum(p[k] for p in pc) / len(pc) for k in range(3)]
                shades[j % 2].append(([W(p) for p in pc], D(c)))
                inner.append(([W(mul(p, 0.96)) for p in pc], D(mul(c, -1))))
    parts = [mesh(shades[0], NIGHT), mesh(shades[1], NIGHT2), mesh(inner, INSIDE)]

    # ribs: golden meridians (cut where the slit is)
    for j in range(0, NLON, 3):
        lon = 2 * math.pi * (j + 0.0) / NLON
        path = []
        for i in range(0, 25):
            p = sph(math.pi / 2 * i / 24, lon, R * 1.004)
            if abs(p[0]) < half + 0.02 and p[2] > back - 0.02:
                break
            path.append(W(p))
        if len(path) > 1:
            parts.append(tube(path, 0.008, GOLD))
    # golden stars on the panels next to the slit
    for lat, lon, r in ((30, -52, 0.055), (52, -98, 0.038), (16, -100, 0.03), (24, 56, 0.05), (55, 98, 0.04),
                        (14, 98, 0.032), (38, 142, 0.045), (62, -45, 0.028), (13, -20 - 45, 0.026)):
        p = sph(math.radians(lat), math.radians(lon), R * 1.012)
        parts.append(star(W(p), D(p), r))
    # the slit's frame: two thick ivory rails from the drum over the top + the end piece at the back
    ends = []
    for s in (-1, 1):
        x = s * half
        rr = math.sqrt(R * R - x * x) * 1.015
        b_end = math.acos(back / rr)
        path = [W([x, rr * math.sin(b_end * i / 20), rr * math.cos(b_end * i / 20)]) for i in range(21)]
        ends.append(path[-1])
        parts.append(tube(path, 0.022, IVORY, seg=8))
    parts.append(tube(ends, 0.022, IVORY, seg=8))
    # the shutter, slid back over the far side
    sh = []
    rr = math.sqrt(R * R - half * half) * 1.05
    b0 = math.acos(back / rr)
    for i in range(5):
        a, b = b0 + 0.5 * i / 5, b0 + 0.5 * (i + 1) / 5
        q = [[x, rr * math.sin(t), rr * math.cos(t)] for x, t in ((-half, a), (half, a), (half, b), (-half, b))]
        sh.append(([W(p) for p in q], D([0, math.sin((a + b) / 2), math.cos((a + b) / 2)])))
    parts.append(mesh(sh, TRIM))
    parts.append(frustum([centre[0], centre[1] - 0.02, centre[2]], [centre[0], centre[1] + 0.035, centre[2]],
                         R * 1.07, R * 1.04, GOLD, seg=24, caps=False))

    if telescope:
        # the pier with its fork, so the tube does not float in the dark
        parts.append(frustum(W([0, 0, -0.02]), W([0, 0.17, -0.02]), 0.09, 0.055, STONE, seg=10))
        for s in (-1, 1):
            parts.append(frustum(W([s * 0.105, 0.05, -0.02]), W([s * 0.105, 0.19, 0]), 0.022, 0.022, GOLD, seg=8))
        e = math.radians(elev)
        d = [0, math.sin(e), math.cos(e)]
        base = [0, 0.14, 0]

        def T(s, off=(0, 0)):   # a point s along the tube; off = (sideways, "above" the tube)
            up = [0, math.cos(e), -math.sin(e)]
            return W([base[0] + d[0] * s + off[0], base[1] + d[1] * s + up[1] * off[1], base[2] + d[2] * s + up[2] * off[1]])

        k = R / 0.5
        seg = lambda a, b, ra, rb, col: parts.append(frustum(T(a * k), T(b * k), ra * k, rb * k, col, seg=20))
        seg(-0.20, 0.74, 0.082, 0.082, WHITE)
        seg(0.74, 1.12, 0.105, 0.112, WHITE)          # dew shield
        for s, r in ((-0.20, 0.096), (0.44, 0.097), (0.72, 0.120), (1.09, 0.130)):
            seg(s, s + 0.055, r, r, GOLD)
        seg(1.145, 1.153, 0.098, 0.098, DARK)         # inside of the mouth
        seg(1.153, 1.157, 0.080, 0.080, "#6fd6ff")    # the lens
        seg(1.157, 1.160, 0.030, 0.030, "#d8f6ff")
        # finder scope
        parts.append(frustum(T(0.40 * k, (0, 0.14 * k)), T(0.82 * k, (0, 0.14 * k)), 0.028 * k, 0.034 * k, GOLD, seg=10))
        for s in (0.48, 0.68):
            parts.append(frustum(T(s * k, (0, 0.06 * k)), T(s * k, (0, 0.13 * k)), 0.012, 0.012, DARK, seg=8))
    return parts


# ───────────────────────── small pieces ─────────────────────────
def cyl(r, h, color, x=0.0, z=0.0, y=0.0, seg=12, top=None):
    return frustum([x, y, z], [x, y + h, z], r, r if top is None else top, color, seg=seg)


def ball(r, color, x=0.0, z=0.0, y=0.0):
    return {"sphere": r, "color": color, "pos": [x, y - r, z], "segments": 16}


def win_f(x, y, z, w, h, color=WARM, frame=IVORY):
    return [box(w + 0.035, h + 0.035, 0.012, frame, x=x, z=z + 0.006, y=y - 0.017), box(w, h, 0.012, color, x=x, z=z + 0.012, y=y),
            box(0.012, h, 0.012, frame, x=x, z=z + 0.016, y=y)]


def win_s(x, y, z, w, h, color=WARM, frame=IVORY):
    return [box(0.012, h + 0.035, w + 0.035, frame, x=x + 0.006, z=z, y=y - 0.017), box(0.012, h, w, color, x=x + 0.012, z=z, y=y),
            box(0.012, h, 0.012, frame, x=x + 0.016, z=z, y=y)]


def drum_window(c, r, ang, y, w=0.11, h=0.2):
    """A round-headed warm window on the drum, `ang` degrees from +z towards +x."""
    a = math.radians(ang)
    n = [math.sin(a), 0, math.cos(a)]
    t = [math.cos(a), 0, -math.sin(a)]
    out = []
    for ww, hh, col, d, dy in ((w + 0.04, h + 0.025, IVORY, 0.005, -0.012), (w, h, WARM, 0.012, 0.0)):
        hw = ww / 2
        pts = [(-hw, 0), (hw, 0)] + [(hw * math.cos(math.pi * i / 8), hh - hw + hw * math.sin(math.pi * i / 8))
                                     for i in range(9)]
        loop = [add_(c, add_(mul(n, r + d), add_(mul(t, u), [0, y + dy + v, 0]))) for u, v in pts]
        out.append(mesh([(loop, n)], col))
    return out


def lamp(x, z, y=0.03):
    return [box(0.022, 0.34, 0.022, DARK, x=x, z=z, y=y), box(0.07, 0.07, 0.07, WARM, x=x, z=z, y=y + 0.34),
            box(0.095, 0.022, 0.095, GOLD, x=x, z=z, y=y + 0.41)]


def moon(x, y, z, r, color=GOLD):
    """A crescent on a wall facing +x."""
    a = [(r * math.cos(t), r * math.sin(t)) for t in [math.radians(60 + 240 * i / 18) for i in range(19)]]
    y0, x0 = a[0][1], a[0][0]
    bulge = []
    for i in range(19):                                    # inner arc between the same two tips, flatter
        s = i / 18
        yy = y0 - 2 * y0 * s
        bulge.append((x0 - 0.55 * r * math.sin(math.pi * s), yy))
    faces = []
    for i in range(18):
        q = [a[i], a[i + 1], bulge[i + 1], bulge[i]]
        faces.append(([[x, y + v, z - u] for u, v in q], [1, 0, 0]))
    return mesh(faces, color)


# ───────────────────────── the observatory ─────────────────────────
def observatory():
    p = [box(1.96, 0.03, 1.96, PLAZA)]
    # ── tower: grassy knoll, stone drum with a gallery, dome + telescope ──
    cx, cz = -0.34, -0.34
    p += [cyl(0.645, 0.07, LAWN, cx, cz, 0.02, seg=20, top=0.61), cyl(0.57, 0.06, "#8fcf6f", cx, cz, 0.09, seg=20, top=0.53),
          cyl(0.485, 0.07, TRIM, cx, cz, 0.14, seg=24),
          cyl(0.455, 0.45, WALL, cx, cz, 0.21, seg=24),
          cyl(0.47, 0.035, GOLD, cx, cz, 0.55, seg=24),
          cyl(0.555, 0.045, STONE, cx, cz, 0.66, seg=24),                   # gallery floor
          cyl(0.465, 0.075, IVORY, cx, cz, 0.705, seg=24)]
    c = [cx, 0, cz]
    for ang in (-28, 14, 56, 98):
        p += drum_window(c, 0.455, ang, 0.29)
    for i in range(24):                                                     # railing posts + handrail
        a = 2 * math.pi * (i + 0.5) / 24
        x, z = cx + 0.54 * math.sin(a), cz + 0.54 * math.cos(a)
        p.append(box(0.014, 0.085, 0.014, DARK, x=x, z=z, y=0.705))
    p.append(tube([[cx + 0.54 * math.sin(2 * math.pi * i / 48), 0.792, cz + 0.54 * math.cos(2 * math.pi * i / 48)]
                   for i in range(48)], 0.009, GOLD, closed=True))
    p += dome_and_telescope([cx, 0.79, cz], 0.485, yaw=-18, elev=47, slit=0.33)
    p.append(cyl(0.48, 0.012, INSIDE, cx, cz, 0.778, seg=24))             # the dark floor seen through the slit

    # ── planetarium wing ──
    x0, x1, z0, z1 = 0.14, 0.9, -0.84, -0.04
    wx, wz, top = (x0 + x1) / 2, (z0 + z1) / 2, 0.6
    p += [box(x1 - x0 + 0.05, 0.08, z1 - z0 + 0.05, TRIM, x=wx, z=wz, y=0.03),
          box(x1 - x0, top - 0.03, z1 - z0, WALL, x=wx, z=wz, y=0.03),
          box(x1 - x0 + 0.06, 0.04, z1 - z0 + 0.06, GOLD, x=wx, z=wz, y=top),
          box(x1 - x0 + 0.02, 0.035, z1 - z0 + 0.02, ROOF, x=wx, z=wz, y=top + 0.04)]
    # the night-sky wall on the +x side: deep blue with a golden moon and stars
    p += [box(0.016, 0.44, z1 - z0 - 0.08, NIGHT, x=x1 + 0.006, z=wz, y=0.13), moon(x1 + 0.017, 0.38, wz + 0.19, 0.12)]
    for dz, y, r in ((0.03, 0.49, 0.05), (-0.13, 0.33, 0.068), (-0.27, 0.48, 0.04), (0.0, 0.21, 0.032),
                     (-0.29, 0.22, 0.045), (0.3, 0.20, 0.03)):
        p.append(star([x1 + 0.017, y, wz + dz], [1, 0, 0], r))
    # small planetarium dome
    dx, dz = wx + 0.04, wz - 0.07
    p += [cyl(0.285, 0.08, IVORY, dx, dz, top + 0.07, seg=24)]
    R, base = 0.265, top + 0.15
    faces = {0: [], 1: []}
    for i in range(6):
        a0, a1 = math.pi / 2 * i / 6, math.pi / 2 * (i + 1) / 6
        for j in range(20):
            o0, o1 = 2 * math.pi * j / 20, 2 * math.pi * (j + 1) / 20
            q = [[dx + R * math.cos(a) * math.sin(o), base + R * math.sin(a), dz + R * math.cos(a) * math.cos(o)]
                 for a, o in ((a0, o0), (a0, o1), (a1, o1), (a1, o0))]
            if i == 5:
                q = q[:3]
            faces[j % 2].append((q, sub([sum(v[k] for v in q) / len(q) for k in range(3)], [dx, base, dz])))
    p += [mesh(faces[0], NIGHT), mesh(faces[1], NIGHT2), cyl(0.295, 0.025, GOLD, dx, dz, base - 0.012, seg=24),
          cyl(0.012, 0.11, GOLD, dx, dz, base + R - 0.01, seg=8), star([dx, base + R + 0.14, dz], [1, 0.1, 1], 0.065)]
    for lat, lon, r in ((32, 30, 0.045), (20, 85, 0.033), (50, 75, 0.028), (24, -15, 0.028), (56, 5, 0.03), (20, 130, 0.035)):
        a, o = math.radians(lat), math.radians(lon)
        n = [math.cos(a) * math.sin(o), math.sin(a), math.cos(a) * math.cos(o)]
        p.append(star(add_([dx, base, dz], mul(n, R * 1.02)), n, r))
    # entrance: steps, glass doors, golden arch, warm windows
    ex = 0.53
    p += [box(0.46, 0.04, 0.17, STONE, x=ex, z=z1 + 0.085, y=0.03), box(0.38, 0.04, 0.10, IVORY, x=ex, z=z1 + 0.05, y=0.07),
          box(0.29, 0.29, 0.016, IVORY, x=ex, z=z1 + 0.008, y=0.11), box(0.25, 0.265, 0.016, GLASS, x=ex, z=z1 + 0.016, y=0.11),
          box(0.016, 0.265, 0.016, IVORY, x=ex, z=z1 + 0.022, y=0.11),
          box(0.014, 0.05, 0.014, GOLD, x=ex - 0.03, z=z1 + 0.028, y=0.22), box(0.014, 0.05, 0.014, GOLD, x=ex + 0.03, z=z1 + 0.028, y=0.22),
          box(0.36, 0.03, 0.09, GOLD, x=ex, z=z1 + 0.045, y=0.405)]
    p += win_f(0.245, 0.19, z1, 0.085, 0.18) + win_f(0.815, 0.19, z1, 0.085, 0.18)
    p += [frustum([ex, 0.51, z1], [ex, 0.51, z1 + 0.016], 0.078, 0.078, NIGHT, seg=20),
          star([ex, 0.51, z1 + 0.02], [0, 0, 1], 0.062)]
    p += [star([sx_, 0.50, z1 + 0.005], [0, 0, 1], 0.03) for sx_ in (0.27, 0.8)]

    # ── the garden: the orrery ──
    ox, oz = 0.47, 0.585
    p += [cyl(0.355, 0.03, IVORY, ox, oz, 0.03, seg=28), cyl(0.315, 0.028, NIGHT, ox, oz, 0.045, seg=28),
          cyl(0.095, 0.07, STONE, ox, oz, 0.07, seg=8, top=0.07), cyl(0.028, 0.23, GOLD, ox, oz, 0.13, seg=8)]
    for i in range(8):
        a = 2 * math.pi * (i + 0.5) / 8
        p.append(star([ox + 0.25 * math.sin(a), 0.0745, oz + 0.25 * math.cos(a)], [0, 1, 0], 0.028))
    sy_ = 0.40
    p.append(ball(0.082, "#ffc62e", ox, oz, sy_))
    for r, tilt, ang, col, pr in ((0.145, 7, 200, "#4fb4ff", 0.040), (0.225, -6, 35, "#ef6a4c", 0.035),
                                  (0.31, 5, 285, "#f2a65a", 0.055)):
        ring = circle([ox, sy_, oz], r, 48, tilt)
        p.append(tube(ring, 0.009, GOLD, closed=True))
        q = ring[int(ang / 360 * 48) % 48]
        p.append(ball(pr, col, q[0], q[2], q[1]))
        if pr > 0.05:   # the ringed planet
            p.append(tube(circle(q, pr * 1.6, 24, 22), 0.007, IVORY, closed=True))

    # ── path, knoll with trees, dish, lamp, bench ──
    p += [box(0.18, 0.012, 0.77, "#efe9dc", x=0.03, z=0.59, y=0.028), box(0.58, 0.012, 0.2, "#efe9dc", x=0.3, z=0.14, y=0.029)]
    p += [box(0.9, 0.035, 0.66, LAWN, x=-0.52, z=0.61, y=0.02),
          cyl(0.3, 0.06, "#8fcf6f", -0.64, 0.6, 0.05, seg=16, top=0.22),
          part(SUB + "tree-large", x=-0.82, y=0.09, z=0.43, scale=0.82),
          part(SUB + "tree-small", x=-0.64, y=0.1, z=0.70, scale=0.85),
          part(SUB + "tree-small", x=-0.87, y=0.05, z=0.80, scale=0.65),
          part(SPC + "satelliteDish_large", x=-0.29, y=0.055, z=0.56, rot=-28, scale=0.44, center=True),
          part(SUB + "tree-small", x=-0.9, y=0.03, z=0.02, scale=0.8),
          part(SUB + "tree-large", x=0.9, y=0.03, z=-0.91, scale=0.85),
          part(HOL + "bench", x=0.89, y=0.03, z=0.52, rot=-90, scale=0.22),
          lamp(0.9, 0.12),
          # the signboard's two posts (the board itself is the recipe's sign: the English word is too wide for the wing)
          box(0.03, 0.14, 0.03, GOLD, x=-0.68, z=0.925, y=0.03), box(0.03, 0.14, 0.03, GOLD, x=-0.08, z=0.925, y=0.03)]
    return p


def flat(parts):
    out = []
    for p in parts:
        out += flat(p) if isinstance(p, list) else [p]
    return out


def recipe():
    s = sign({"sk": "HVEZDÁREŇ", "en": "OBSERVATORY", "cs": "HVĚZDÁRNA"}, NIGHT)
    return {"id": "cand-observatory", "level": 3, "kind": "building", "nameSK": "Hvezdáreň", "nameEN": "Observatory",
            "nameCS": "Hvězdárna", "footprint": [2, 2], "parts": flat(observatory()),
            "signs": [{**s, "pos": [-0.38, 0.19, 0.95], "rot": 0}]}


def main():
    os.makedirs(OUT, exist_ok=True)
    json.dump([recipe()], open(f"{OUT}/recipes.json", "w"), indent=1, ensure_ascii=False)
    print(f"{OUT}/recipes.json")
    if "--no-render" not in sys.argv:
        env = {**os.environ, "DEVELOPER_DIR": "/Applications/Xcode.app/Contents/Developer"}
        subprocess.run(["swift", "tools/render/render_sprites.swift", f"{OUT}/recipes.json", OUT], check=True, env=env)


if __name__ == "__main__":
    main()
