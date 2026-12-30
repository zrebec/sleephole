#!/usr/bin/env python3
"""Candidate render of a level-3 AMUSEMENT PARK (4×4) for the owner's pick.

NOT part of recipes.json – nothing is installed into assets/sprites.
    build/l3-candidates/park/recipes.json   the recipe
    build/l3-candidates/park/obj/           generated solids + the mirrored coaster ramp
    build/l3-candidates/park/L3/            the rendered sprite

Usage (repo root; the renderer needs the Bash sandbox DISABLED):
    python3 tools/render/l3_park.py [--no-render]
"""
import hashlib
import json
import math
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_recipes import ROOT, part, box, plate, sign, SUB, HOL, NAT   # noqa: E402
from PIL import Image                                                  # noqa: E402

OUT = "build/l3-candidates/park"
CK = "Coaster Kit/Models/OBJ format/"
PLAZA, LAWN, WHITE, DARK = "#d8d5e3", "#7cc26a", "#f5f3ee", "#4a4a5e"
RED, YELLOW, BLUE, TEAL, PINK, ORANGE, PURPLE = "#e2524a", "#f6c445", "#4a86d8", "#38b6a5", "#ee7fae", "#f08a3c", "#8d6cc9"
FUN = [RED, YELLOW, BLUE, TEAL, PINK, ORANGE, PURPLE]


# ───────────────────────── generated solids ─────────────────────────
def _solid(faces, color):
    """A convex solid from vertex loops, written once as OBJ + MTL; returns the recipe `src` ("@…")."""
    key = hashlib.md5(json.dumps([faces, color]).encode()).hexdigest()[:10]
    base = f"{OUT}/obj/s{key}"
    os.makedirs(f"{OUT}/obj", exist_ok=True)
    mid = [sum(p[i] for f in faces for p in f) / sum(len(f) for f in faces) for i in range(3)]
    v, vn, fl = [], [], []
    for f in faces:
        n = [0.0, 0.0, 0.0]
        for a, b in zip(f, f[1:] + f[:1]):
            n[0] += (a[1] - b[1]) * (a[2] + b[2])
            n[1] += (a[2] - b[2]) * (a[0] + b[0])
            n[2] += (a[0] - b[0]) * (a[1] + b[1])
        length = math.sqrt(sum(c * c for c in n)) or 1.0
        n = [c / length for c in n]
        centre = [sum(p[i] for p in f) / len(f) for i in range(3)]
        if sum(n[i] * (centre[i] - mid[i]) for i in range(3)) < 0:
            f, n = f[::-1], [-c for c in n]
        vn.append("vn %.5f %.5f %.5f" % tuple(n))
        idx = []
        for p in f:
            v.append("v %.5f %.5f %.5f" % tuple(p))
            idx.append(f"{len(v)}//{len(vn)}")
        fl += [f"f {idx[0]} {idx[i]} {idx[i + 1]}" for i in range(1, len(idx) - 1)]
    rgb = [int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    name = os.path.basename(base)
    with open(base + ".mtl", "w") as m:
        m.write("newmtl m%s\nKd %.5f %.5f %.5f\n" % (key, *rgb))
    with open(base + ".obj", "w") as o:
        o.write(f"mtllib {name}.mtl\ng solid\nusemtl m{key}\n" + "\n".join(v + vn + fl) + "\n")
    return "@" + base


def extrude(poly, t, color, x=0.0, y=0.0, z=0.0, rot=0):
    """Convex polygon in the x/y plane, `t` thick along z (centred)."""
    a = [[px, py, t / 2] for px, py in poly]
    b = [[px, py, -t / 2] for px, py in poly]
    n = len(poly)
    faces = [a, b] + [[a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]] for i in range(n)]
    return {"src": _solid(faces, color), "pos": [x, y, z], "rot": rot}


def cyl(r, h, color, x=0.0, z=0.0, y=0.0, seg=16, top=None):
    return {"cone": [r, r if top is None else top, h], "color": color, "pos": [x, y, z], "segments": seg}


def ball(r, color, x=0.0, z=0.0, y=0.0, seg=8):
    return {"sphere": r, "color": color, "pos": [x, y, z], "segments": seg}


# ───────────────────────── roller coaster ─────────────────────────
S = 0.3          # scale of every Coaster Kit track piece
BASE = 0.075     # ground level of the track


def painted(name, mirror=False):
    """A copy of a Kenney track piece with its blue colormap swatch painted yellow, optionally x-mirrored
    (the kit's corners turn one way only; a down ramp needs the other one)."""
    d = f"{OUT}/obj/{'mirror' if mirror else 'yellow'}"
    src = ROOT + CK
    os.makedirs(d + "/Textures", exist_ok=True)
    out = []
    for line in open(src + name + ".obj"):
        t = line.split()
        if mirror and t and t[0] in ("v", "vn"):
            t[1] = str(-float(t[1]))
            line = " ".join(t) + "\n"
        elif mirror and t and t[0] == "f":
            line = "f " + " ".join(reversed(t[1:])) + "\n"
        out.append(line)
    open(f"{d}/{name}.obj", "w").write("".join(out))
    open(f"{d}/{name}.mtl", "w").write(open(src + name + ".mtl").read())
    im = Image.open(src + "Textures/colormap.png").convert("RGBA")
    im.paste(im.crop((128, 256, 192, 384)), (320, 256))          # blue swatch ← yellow swatch
    im.save(d + "/Textures/colormap.png")
    return f"@{d}/{name}"


def turn(rot, lx, lz):
    """Local (x, z) of a piece → world offset for a yaw of `rot` degrees."""
    a = math.radians(rot)
    return lx * math.cos(a) + lz * math.sin(a), -lx * math.sin(a) + lz * math.cos(a)


class Turtle:
    def __init__(self, x, z, head):
        self.p, self.head, self.parts, self.nodes = [x, BASE, z], head, [], []

    def _move(self, rot, lx, ly, lz):
        dx, dz = turn(rot, lx * S, lz * S)
        return [self.p[0] + dx, self.p[1] + ly * S, self.p[2] + dz]

    def _put(self, src, pos, rot):
        self.parts.append({"src": src, "pos": [round(c, 4) for c in pos], "rot": rot % 360, "scale": S})

    def _go(self, end, dh=0):
        self.p, self.head = end, self.head + dh
        self.nodes.append((list(self.p), self.head % 360))

    def straight(self):
        self._put(painted("coaster-steel-straight"), self.p, self.head)
        self._go(self._move(self.head, 0, 0, 4))

    def short(self):
        self._put(painted("coaster-steel-track"), self._move(self.head, 0, 0, 0.5), self.head)
        self._go(self._move(self.head, 0, 0, 1))

    def corner(self):
        self._put(painted("coaster-steel-corner-small"), self.p, self.head)
        self._go(self._move(self.head, -2, 0, 2), -90)

    def loop(self):
        self._put(painted("coaster-steel-looping"), self.p, self.head)
        self._go(self._move(self.head, -1, 0, 0))

    def ramp_up(self):
        self._put(painted("coaster-steel-corner-small-ramp"), self.p, self.head)
        self._go(self._move(self.head, -2, 1, 2), -90)

    def ramp_down(self):
        rot = self.head + 90                      # the mirrored ramp, driven backwards
        dx, dz = turn(rot, 2 * S, 2 * S)
        start = [self.p[0] - dx, self.p[1] - S, self.p[2] - dz]
        self._put(painted("coaster-steel-corner-small-ramp", mirror=True), start, rot)
        self._go(start, -90)

    def hill_up(self):
        self._put(painted("coaster-steel-straight-hill-complete"), self.p, self.head)
        self._go(self._move(self.head, 0, 1, 4))

    def hill_down(self):
        end = self._move(self.head, 0, -1, 4)
        self._put(painted("coaster-steel-straight-hill-complete"), end, self.head + 180)
        self._go(end)


def support(x, z, top):
    """Kit support column stretched to `top`."""
    h = top - 0.03
    return {"src": CK + "support-large", "pos": [round(x, 3), 0.03, round(z, 3)], "scale": S,
            "pose": {"support-large*": {"scale": [1, round(h / S, 3), 1]}}}


X0 = 1.82   # centre line of the outer (right) straight


def coaster_parts():
    t = Turtle(X0, -1.2, 0)
    t.straight(); t.loop(); t.straight()
    t.corner(); t.short(); t.ramp_up()
    t.hill_up(); t.hill_down()
    t.ramp_down(); t.short(); t.short(); t.corner()
    assert math.dist(t.p, [X0, BASE, -1.2]) < 1e-6 and t.head % 360 == 0, (t.p, t.head)
    p = list(t.parts)
    inner = t.nodes[5][0][0]                      # x of the raised inner side
    crest = t.nodes[6][0]
    for z, y in ((1.2, BASE + S), (crest[2] + 0.6, BASE + 1.5 * S), (crest[2], BASE + 2 * S),
                 (crest[2] - 0.6, BASE + 1.5 * S), (-1.2, BASE + S)):
        p.append(support(inner, z, y + 0.07))
    return p


def train():
    """Two-car + engine train on the front half of the outer straight, nose towards the front."""
    x, y = X0 - S, BASE + 0.2 * S
    cars = [("coaster-train-front", 1.04), ("coaster-train", 0.63), ("coaster-train", 0.23)]
    return [{"src": CK + n, "pos": [x, y, z], "rot": 180, "scale": S} for n, z in cars]


# ───────────────────────── Ferris wheel ─────────────────────────
def ferris(cx, cz, angle=9.0, R=0.95, yaw=45):
    """The whole wheel; `angle` turns rim, spokes and gondolas (for a later animation)."""
    hub = R + 0.3
    nx, nz = turn(yaw, 0, 1)
    at = lambda d: (cx + nx * d, cz + nz * d)

    def quad(poly, t, color, d=0.0):
        x, z = at(d)
        return extrude([(round(a, 4), round(b, 4)) for a, b in poly], t, color, x, hub, z, yaw)

    def pt(a, r):
        a = math.radians(a)
        return r * math.cos(a), r * math.sin(a)

    def bar(p, q, w):
        dx, dy = q[0] - p[0], q[1] - p[1]
        k = w / 2 / math.hypot(dx, dy)
        ox, oy = -dy * k, dx * k
        return [(p[0] + ox, p[1] + oy), (q[0] + ox, q[1] + oy), (q[0] - ox, q[1] - oy), (p[0] - ox, p[1] - oy)]

    out = []
    N, G = 24, 12
    for d in (-0.11, 0.11):
        for i in range(N):
            a, b = angle + 360 * i / N, angle + 360 * (i + 1) / N
            out.append(quad([pt(a, R - 0.06), pt(a, R), pt(b, R), pt(b, R - 0.06)], 0.035, RED, d))
            out.append(quad([pt(a, R * 0.52 - 0.025), pt(a, R * 0.52), pt(b, R * 0.52), pt(b, R * 0.52 - 0.025)], 0.025, BLUE, d))
        for i in range(G):
            out.append(quad(bar((0, 0), pt(angle + 360 * i / G, R - 0.03), 0.028), 0.022, WHITE, d))
    for i in range(G):
        gx, gy = pt(angle + 360 * i / G, R - 0.03)
        col = [YELLOW, TEAL, PINK, BLUE, ORANGE, PURPLE][i % 6]
        out.append(quad(bar((gx, gy), (gx, gy - 0.07), 0.018), 0.018, DARK))
        out.append(quad([(gx - 0.105, gy - 0.085), (gx - 0.055, gy - 0.05), (gx + 0.055, gy - 0.05), (gx + 0.105, gy - 0.085)], 0.2, WHITE))
        out.append(quad([(gx - 0.085, gy - 0.215), (gx + 0.085, gy - 0.215), (gx + 0.105, gy - 0.135), (gx - 0.105, gy - 0.135)], 0.18, col))
        out.append(quad([(gx - 0.085, gy - 0.135), (gx + 0.085, gy - 0.135), (gx + 0.085, gy - 0.085), (gx - 0.085, gy - 0.085)], 0.13, DARK))
    for d in (-0.21, 0.21):                       # A-frame
        for s in (-1, 1):
            out.append(quad(bar((0, 0), (s * R * 0.55, -hub + 0.06), 0.075), 0.05, "#5f6fb5", d))
        out.append(quad(bar((-R * 0.3, -hub * 0.55), (R * 0.3, -hub * 0.55), 0.045), 0.04, "#5f6fb5", d))
    out += [quad([pt(360 * i / 16, 0.13) for i in range(16)], 0.5, DARK),
            quad([pt(360 * i / 16, 0.095) for i in range(16)], 0.03, YELLOW, 0.26),
            quad([pt(90 + 72 * i, 0.055) for i in range(5)], 0.02, RED, 0.28)]
    out.append({**quad([(-R * 0.7, -hub + 0.03), (R * 0.7, -hub + 0.03), (R * 0.7, -hub + 0.09), (-R * 0.7, -hub + 0.09)], 0.56, "#aaa6bf")})
    return out


# ───────────────────────── carousel, gate, decoration ─────────────────────────
def roof(cx, cz, y, r, h, n=16, colors=(RED, WHITE)):
    out = []
    for i in range(n):
        a, b = 2 * math.pi * i / n, 2 * math.pi * (i + 1) / n
        base = [[0, 0, 0], [round(r * math.cos(a), 4), 0, round(r * math.sin(a), 4)], [round(r * math.cos(b), 4), 0, round(r * math.sin(b), 4)]]
        top = [0, h, 0]
        faces = [base, [base[0], base[1], top], [base[1], base[2], top], [base[2], base[0], top]]
        col = colors[i % 2]
        out.append({"src": _solid(faces, col), "pos": [cx, y, cz]})
        out.append(ball(0.028, YELLOW if i % 2 else BLUE, round(cx + r * math.cos(a), 3), round(cz + r * math.sin(a), 3), y - 0.045))
    return out


def carousel(cx, cz):
    out = [cyl(0.52, 0.05, "#aaa6bf", cx, cz, 0.03), cyl(0.47, 0.05, YELLOW, cx, cz, 0.08),
           cyl(0.1, 0.42, TEAL, cx, cz, 0.13)]
    for i in range(8):
        a = 2 * math.pi * (i + 0.3) / 8
        x, z = cx + 0.34 * math.cos(a), cz + 0.34 * math.sin(a)
        col = [WHITE, PINK, BLUE, ORANGE][i % 4]
        yaw = -math.degrees(a)
        lift = 0.06 if i % 2 else 0.0
        out.append(box(0.016, 0.42, 0.016, "#e0b64a", x=x, z=z, y=0.13))
        hx, hz = turn(yaw, 0, 0.065)
        out += [{**box(0.065, 0.07, 0.14, col, x=x, z=z, y=0.21 + lift), "rot": yaw},
                {**box(0.05, 0.08, 0.05, col, x=x + hx, z=z + hz, y=0.25 + lift), "rot": yaw}]
    out += [cyl(0.55, 0.075, BLUE, cx, cz, 0.55)]
    out += roof(cx, cz, 0.625, 0.57, 0.34)
    out += [box(0.015, 0.16, 0.015, DARK, x=cx, z=cz, y=0.95), ball(0.04, YELLOW, cx, cz, 0.94),
            extrude([(0, 0), (0.15, -0.045), (0, -0.09)], 0.01, RED, cx + 0.005, 1.12, cz, 45)]
    return out


def gate(cx, z):
    out = []
    for s in (-1, 1):
        x = cx + s * 0.74
        out += [box(0.22, 0.6, 0.22, PURPLE, x=x, z=z, y=0.03), box(0.26, 0.05, 0.26, YELLOW, x=x, z=z, y=0.63),
                *roof(x, z, 0.68, 0.18, 0.28, 8, (RED, YELLOW)),
                box(0.012, 0.18, 0.012, DARK, x=x, z=z, y=0.94),
                extrude([(0, 0), (0.14, -0.045), (0, -0.09)], 0.008, TEAL, x + 0.006, 1.12, z, 0),
                box(0.07, 0.26, 0.012, YELLOW, x=x, z=z + 0.114, y=0.2)]
    out.append(box(1.3, 0.27, 0.09, BLUE, x=cx, z=z, y=0.42))
    for i in range(11):
        out.append(ball(0.027, YELLOW if i % 2 else WHITE, cx - 0.6 + i * 0.12, z + 0.045, 0.69))
    return out


def balloons(x, z, y=0.55):
    out = [box(0.008, y - 0.03, 0.008, DARK, x=x, z=z, y=0.03)]
    for dx, dz, dy, c in ((0, 0, 0.09, RED), (-0.07, 0.03, 0.0, YELLOW), (0.07, -0.02, 0.01, BLUE), (0.01, 0.06, -0.02, PINK)):
        out.append(ball(0.06, c, x + dx, z + dz, y + dy - 0.04, 10))
    return out


def bunting(a, b, y, n=9):
    """A string of pennants between two posts."""
    out = [box(0.02, y, 0.02, DARK, x=p[0], z=p[1], y=0.03) for p in (a, b)]
    yaw = math.degrees(math.atan2(-(b[1] - a[1]), b[0] - a[0]))
    for i in range(n):
        k = (i + 0.5) / n
        x, z = a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k
        sag = 0.08 * math.sin(math.pi * k)
        out.append(extrude([(-0.045, 0), (0.045, 0), (0, -0.1)], 0.008, FUN[i % len(FUN)], round(x, 3), round(y + 0.03 - sag, 3), round(z, 3), round(yaw, 1)))
    return out


def stall(name, x, z, rot=0):
    return part(CK + name, x=x, z=z, y=0.03, rot=rot, scale=0.3)


def tree(x, z, big=True):
    return part(SUB + ("tree-large" if big else "tree-small"), x=x, z=z, y=0.03)


def build():
    p = [plate(4, PLAZA)]
    # lawns (the big one fills the inside of the coaster) and the paths
    for w, d, x, z in ((1.36, 2.7, 0.83, 0.0), (0.34, 2.5, -1.76, -0.2), (1.5, 0.32, -0.9, -1.76)):
        p.append(box(w, 0.012, d, LAWN, x=x, z=z, y=0.028))
    for w, d, x, z in ((0.5, 1.15, -0.86, 1.36), (0.42, 1.35, -0.55, 0.2)):
        p.append(box(w, 0.012, d, "#efd9a8", x=x, z=z, y=0.032))
    p += ferris(-0.92, -0.92)
    p += coaster_parts() + train()
    p += carousel(-1.27, 0.46)
    p += gate(-0.86, 1.74)
    # inside the coaster: a pond with lilies, flowers, two trees
    p += [cyl(0.36, 0.022, "#aaa6bf", 0.62, -0.55, 0.03, 20), cyl(0.31, 0.03, "#6cc3e8", 0.62, -0.55, 0.03, 20),
          cyl(0.035, 0.16, WHITE, 0.62, -0.55, 0.05), ball(0.055, "#bfe6fa", 0.62, -0.55, 0.19),
          part(NAT + "lily_large", x=0.48, z=-0.42, y=0.06, scale=0.7)]
    for i, (x, z) in enumerate([(x0 + dx, z0 + dz) for x0, z0 in ((0.42, 0.65), (0.85, 0.98), (1.1, -0.35), (0.4, -1.2))
                                 for dx, dz in ((0, 0), (0.09, 0.03), (0.02, 0.1), (-0.07, 0.07), (0.1, 0.13))]):
        p.append(part(NAT + ("flower_redA", "flower_yellowA", "flower_purpleA")[i % 3], x=x, z=z, y=0.038, scale=0.55))
    p += [stall("stall-food", 0.5, 0.12, 180), stall("stall-drinks", 0.95, -1.12, 180), tree(0.55, -0.65, False)]
    p += [stall("stall-food", -0.42, 1.02, 90), stall("stall-drinks", -0.38, 0.1, 90),
          stall("stall-information", -1.73, -0.62, 90),
          part(HOL + "bench", x=-1.5, z=1.18, y=0.03, rot=90, scale=0.24)]
    p += [tree(-1.78, -1.75), tree(-1.78, -1.1, False), tree(-1.8, 1.72, False)]
    p += balloons(-0.18, 1.38, 0.62) + balloons(-1.62, 1.5, 0.55)
    p += bunting((-1.86, 0.98), (-1.86, -0.2), 0.62)
    signs = [{**sign({"sk": "ZÁBAVNÝ PARK", "en": "FUNFAIR", "cs": "ZÁBAVNÍ PARK"}, "#c9342f"), "pos": [-0.86, 0.555, 1.83], "width": 1.18}]
    return [{"id": "cand-park", "level": 3, "kind": "building", "nameSK": "Zábavný park", "nameEN": "Amusement park",
             "nameCS": "Zábavní park", "footprint": [4, 4], "parts": p, "signs": signs}]


def main():
    os.makedirs(OUT, exist_ok=True)
    json.dump(build(), open(f"{OUT}/recipes.json", "w"), indent=1, ensure_ascii=False)
    if "--no-render" not in sys.argv:
        env = {**os.environ, "DEVELOPER_DIR": "/Applications/Xcode.app/Contents/Developer"}
        subprocess.run(["swift", "tools/render/render_sprites.swift", f"{OUT}/recipes.json", OUT], check=True, env=env)


if __name__ == "__main__":
    main()
