#!/usr/bin/env python3
"""Snowy twins of the town sprites – the 2D painter of technique C "Maľovaný" (build 15, step 15b).

What it does
  For every file named in assets/sprites/catalog.json (`file`, `fileEN`, `fileCS`: 289 PNGs) it paints snow onto the
  SHIPPED PNG and writes the twin with the same relative path and the same pixel size into assets/sprites-snow/ (PNG,
  optimize=True). The shipped pixels are the base, so walls, windows and signs stay byte-identical outside the snow.
  Where the snow goes comes from the analysis passes `render_sprites.swift` renders with SNOW_PASSES set (the same
  scene as the shipped sprite – see its header): light (the shading), ma / mb / mc (3x masks: up-facing, flat, plate,
  sign, water, vehicle, bench, no-snow, foliage) and mh (the world height + the part index per pixel).

  The look is the owner's pick C (sample "C-malovany") with his four changes (brief 15b, rules T, R, Rd, F, S, G):
    T  trees / bushes: a cap on the top of every crown and every pine tier (the top part of each vertical run of the
       crown, split where the height jumps; never more than half of a tier's visible pixels, so a round bush is no
       snowball), green below, C's hand-drawn edge and a short scalloped lip. Bushes modelled into a building's own
       mesh (one textured mesh, the renderer cannot tag them) are found as green dome-shaped blobs on the ground;
       vehicles (a green car, bonnet or truck) are never bushes – they get the vehicle caps.
    R  roofs: the snow stops short of every free lower roof edge (eaves, verges – the surface drops away below it) so a
       band of the roof's own colour stays (9 – 11.5 px, at most 45 % of a shallow roof's depth; on the small roofs of
       decorations 28 % of the roof's typical depth, so the gazebo stays red and the band follows its eave); C's
       scalloped lip (3 – 6 px) hangs into the band but always leaves BAND_KEEP px of it; a sloped roof standing on a
       level ledge ends at the ledge; where a higher wall rises in front, the snow goes up to it (no band, no lip);
       raised rims and level parapet rings round a lower roof keep their colour; solar panels (cells and frame bars)
       stay clear; floors under a roof, plinths and steps are no roofs (C's cap and lip); a stack of near-identical
       thin, long surfaces floor after floor (a tower's sunshades) are ledges as a family – all capped, never a band
       on every other one. The band has no lone 1 – 2 px columns (no roof-colour spike, no white drip across it); a
       band along a steep edge gets no lip (no white streaks), and no lip hangs over a flame or a flower.
    Rd roads: the asphalt keeps C's dusting; a windrow of snow runs along the centre line (7 – 11 px with lumpy edges,
       exactly 9 px and centred in the last 12 px at every edge the road continues through, soft round tips before
       junctions (each arm its own length), crossings and dead ends, a 1 – 2 px shaded lower edge, one or two wheel gaps
       with round ends per straight tile) plus a thin broken remnant along both kerbs that covers the kerb's face.
       The lane marking outside the windrow is dusted like the asphalt (no thin white tail past a tip or in a gap);
       a crossing's stripes and stop lines stay white.
    F  facades: no snow on frames, jambs and mullions narrower than 3 px (sills and ledges ≥ 3 px keep their cap);
       faces the height pass shows to be vertical get none either (smoothed normals make some look up-facing). A floor
       band or cornice running 40 px or more along a facade at the depth limit is decided once, as a whole (capped,
       with its lip), not pixel row by pixel row; a cap fragment under 3 x 3 px on a frame's corner is a speck and
       goes. A lip never hangs as a lone 1 px column (no white ticks across rims).
    S  sites / ruins: plate snow = ground snow; 2 – 4 separate larger trodden patches of bare soil near the middle (never
       all in one half: of a long plate along it, of a square one left or right on the screen; at least 3 on a 2x4 or
       4x4 plate) with soft 2 – 3 px edges, no speckle.
    G  terrain and plates: uniform snow to the tile edge, no lip at a tile edge; anti-aliased edge pixels get the full
       snow colour and a plate's side the light shade; a plate's half-transparent upper rim takes the colour of the top
       surface right below it (asphalt stays asphalt), so tiles meet without a seam.
  New buildings of step 18a (by id, the tables TOWN18 … INDOOR below): lawns are never taken for bushes, pitches and
  courts keep a tint and their lines, the two barrel roofs get one band at the eave, the castles' and the funfair's
  bands are wider so their colours tell, the hotel's pool is ice and the indoor pool's hall gets no snow (its roof
  ring and canopy do); the outdoor pool's slide, the carousel under its roof, the station's thin lamp posts and the
  hotel's planter boxes get none; teal doors are not bushes; thin lawn strips are snow; the small tables stay as in summer.
  Everything else as in C: ice, caps on vehicles / scaffolds / cranes on flat tops only, bluish shadows, signs untouched.

How to run (repo root; normally through tools/render/make_snow.sh)
  python3 tools/render/snow_compose.py [--passes build/snow/passes] [--render build/snow/render]
                                       [--recipes build/snow/recipes.json] [--out assets/sprites-snow]
                                       [--analysis build/snow/analysis] [--jobs 4] [id ...]
  No ids = all 243 catalog entries. --render is the renderer's own output folder: its catalog.json has the natural
  canvas of the o-crane-NN frames (before tools/render/align_frames.py padded them), used to place their passes.
  --analysis receives one .npz per file (the masks the gates are measured on + a hash of the file's inputs and one of
  this painter's source).

Needs
  Python 3 with numpy, scipy (scipy.ndimage – this Mac has scipy 1.9.3) and Pillow. Deterministic: no clock, no
  unseeded randomness; all noise is seeded by the sprite id without the frame suffix (-NN) and the language suffix,
  so the 16 crane frames share their snow and the sign variants equal the Slovak twin outside the sign.
"""
import argparse
import hashlib
import json
import os
import re
import sys
import zlib
from multiprocessing import Pool

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

SPR = "assets/sprites"
SS = 3                                        # the mask passes are rendered 3x
PPU = 181.0                                   # = render_sprites.swift
HALF_W = 0.70710678 * PPU                     # a tile's half width in px (x − z)
HALF_H = 0.35355339 * PPU                     # a tile's half height in px (x + z)
KY = 0.8660254 * PPU                          # px per world unit of height

LIT = np.array([244, 248, 255], np.float32)       # #f4f8ff
SHADE = np.array([212, 224, 240], np.float32)     # #d4e0f0
DEEP = np.array([186, 204, 228], np.float32)      # faces turned away from the light
LIP_FACE = np.array([232, 240, 252], np.float32)
LIP_LINE = np.array([150, 170, 204], np.float32)  # thin blue-grey underside of a lip
SHADOW_RGB = np.array([58, 78, 120], np.float32)  # ground shadow on snow
ICE = np.array([196, 228, 244], np.float32)
DUST = np.array([206, 216, 234], np.float32)      # a light dusting over asphalt
RIDGE = np.array([178, 194, 220], np.float32)     # the shaded lower edge of the road windrow

# rule R – roof rims
TAU_SURF = 0.015        # world units: a vertical step larger than this between two up-facing pixels = another surface
TAU_RISE = 0.006        # world units: a neighbour this much higher is a wall / rim in front (below) or behind (above)
SHORT_RUN = 10          # px: free-bottom runs up to this long are ledges / sills (wall above) or rims (no wall above)
PARAPET = 16            # px: a ring this thin round a lower roof is a parapet (keeps its colour), not a roof
BAND = (9.0, 11.5)      # px: the uncovered band above a free lower roof edge (smooth hand-drawn wobble); C's lip
                        # (3 – 6 px) hangs into it, so 3 – 7 px of the roof's colour stay visible
BAND_KEEP = 3           # px of the band that always stay pure roof colour under C's lip (+ 1 px of the lip's shade)
LOW_SURF = 0.12         # world units: a surface this low (a floor, a plinth, a step) is no roof – C's cap and lip
# rule F – facade slivers
SLIVER = 7              # 3x sub-pixels: no snow where the up-facing strip is less than 7 sub-px (2.3 px) deep or wide
SPECK = 81              # 3x sub-px: a piece of cap smaller than this (3 x 3 px) left on a frame's corner is a speck
LEDGE_LEN = 40          # px: … but a strip that runs on along the facade this far (a floor band, a cornice: a ledge)
LEDGE_MIN = SLIVER      # 3x sub-px: … and is this deep in the median is kept whole (its pixel staircase is 6 – 8)
LEDGE_DEPTH = 12        # 3x sub-px: strips up to 4 px deep are measured that way (deeper ones are surfaces)
LEDGE_FAMILY = 3        # surfaces: this many near-identical thin, long ones at different heights = a stack of ledges
LEDGE_MAX = 13.5        # px: … up to this deep (the 10 px roof / ledge limit cut such a stack in two at random)
# rule T – trees
TAU_FOL = 0.012         # world units: a height jump that splits two pine tiers in a column (a crown changes <= 0.0081/px)
TAU_FOL_H = 0.008       # world units: two horizontally adjacent crown pixels belong to one tier
FOL_FRAC = 0.50         # the cap covers the top half of each tier's visible height range …
FOL_AREA = 0.50         # … but never more than this share of the tier's visible pixels (a round bush seen from above
                        # is mostly its upper half – without this limit it turns into a snowball)
FOL_WOB = 1.8           # px: the scalloped wobble of a cap's lower edge
BUSH_H = (0.10, 0.32)   # world units: a green blob of a building's own mesh with its foot below 0.10 and its top below
BUSH_DH = 0.05          # 0.32, at least 0.05 tall, is a bush (the renderer cannot tag it – one textured mesh)
# rule Rd – roads
W9 = 9.0 / 128.0        # world: a band 9 px tall (column thickness) along a tile axis
JOIN = 0.105            # world: 15 px along the axis from a continuing edge: band exactly W9, centred, no gap
JOIN_BLEND = 0.06
R_JUNCTION = 0.22       # world: arms of T-junctions / the crossroad end this far from the tile centre
# rule S – sites
MIN_BLOB = 120          # px: no island or hole of soil / snow smaller than this on a site / ruin plate
# step 18a – narrow rules by id for the 20 new buildings (no older twin is touched by them)
TOWN18 = {"l3-stadium-a", "l3-stadium-b", "l3-sports-hall-a", "l3-sports-hall-b", "l3-pool-outdoor", "l3-pool-indoor",
          "l3-station-a", "l3-station-b", "l3-cinema-a", "l3-cinema-b", "l3-post-office-a", "l3-post-office-b",
          "l3-hotel-a", "l3-hotel-b", "l3-church-a", "l3-church-b", "l3-observatory", "l4-amusement-park",
          "l4-castle-a", "l4-castle-b"}
LAWN_TOP = 0.065        # world units: below this a green surface of these buildings is a lawn or a pitch, never a bush
COURTS = {"l3-stadium-a", "l3-stadium-b", "l3-sports-hall-a", "l3-sports-hall-b"}    # pitches and courts stay legible
ARCHES = {"l3-sports-hall-a", "l3-station-b"}        # barrel roofs of flat segments: one band, at the eave only
WIDE_BAND = {"l4-castle-a": (18.0, 23.0), "l4-castle-b": (18.0, 23.0), "l4-amusement-park": (14.0, 18.0)}
BAND_MIN_W = {"l4-castle-a": 20, "l4-castle-b": 20}  # px: narrower pieces of a band are dropped
OPEN_WATER = {"l3-hotel-b"}                          # a pool whose water is not one of the renderer's two blues
INDOOR = {"l3-pool-indoor": (-0.86, 0.84, -0.86, 0.72, 0.2)}   # x0, x1, z0, z1, height: under a roof, no snow
NO_PARAPET = {"l3-pool-indoor"}                       # its roof ring and canopy look like parapets but are roofs
NO_MESH_BUSH = {"l3-cinema-b", "l3-stadium-b"}        # their teal doors look like bushes; the real ones are tagged
LAWNS = {"l3-observatory", "l4-castle-a", "l4-castle-b"}     # lawn strips between rocks are too thin for rule R / F


def kept_parts(sid, rec):
    """Recipe parts of the new buildings that get no snow (tree caps stay): the renderer's part index is i + 1."""
    out = []
    for i, p in enumerate(rec["parts"]):
        src, box, pos = p.get("src") or "", p.get("box"), p.get("pos") or [0, 0, 0]
        if (sid == "l3-pool-outdoor" and p.get("color") in ("#f2b632", "#e8803a") and box and box[2] > 0.15) \
                or (sid == "l3-pool-indoor" and p.get("color") == "#9fc3e8") \
                or (sid == "l3-station-a" and box and box[0] <= 0.022 and p.get("color") == "#33344a") \
                or (sid == "l3-hotel-b" and src.endswith("/planter")) \
                or (sid == "l3-pool-outdoor" and box
                    and (box[0] in (0.09, 0.075) and box[1] in (0.025, 0.035)    # the sun loungers, as in summer
                         or box == [0.016, 0.1, 0.016])) \
                or (sid == "l4-amusement-park" and pos[1] < 0.5 and np.hypot(pos[0] + 1.27, pos[2] - 0.46) < 0.5):
            out.append(i + 1)
    assert not out or max(out) < 254, f"{sid}: part index over the renderer's cap"
    return out


def table_parts(sid, rec):
    """(part index, height) of the small tables under the parasols: as in summer, or they melt into the snow."""
    if sid not in ("l3-hotel-b", "l3-pool-outdoor"):
        return []
    return [(i + 1, p["pos"][1] + 0.13) for i, p in enumerate(rec["parts"]) if "/detail-parasol" in (p.get("src") or "")]


def smooth_noise(h, w, cell, rng):
    """C's value noise: a random grid every `cell` px, smoothstep-interpolated, values 0..1."""
    gh, gw = h // cell + 3, w // cell + 3
    g = rng.rand(gh, gw)
    ys = np.arange(h) / cell
    xs = np.arange(w) / cell
    y0 = ys.astype(int)
    x0 = xs.astype(int)
    fy = ys - y0
    fx = xs - x0
    fy = fy * fy * (3 - 2 * fy)
    fx = fx * fx * (3 - 2 * fx)
    a = g[np.ix_(y0, x0)]
    b = g[np.ix_(y0, x0 + 1)]
    c = g[np.ix_(y0 + 1, x0)]
    d = g[np.ix_(y0 + 1, x0 + 1)]
    top = a * (1 - fx)[None, :] + b * fx[None, :]
    bot = c * (1 - fx)[None, :] + d * fx[None, :]
    return (top * (1 - fy)[:, None] + bot * fy[:, None]).astype(np.float32)


def noise_at(t, cell, rng, n=4096):
    """1D value noise sampled at arbitrary positions t (>= 0), smoothstep-interpolated, values 0..1."""
    g = rng.rand(n)
    u = np.clip(np.asarray(t, np.float64) / cell, 0, n - 2)
    i = u.astype(int)
    f = u - i
    f = f * f * (3 - 2 * f)
    return (g[i] * (1 - f) + g[i + 1] * f).astype(np.float32)


def down(a):
    """3x3 box average of a 3x bool / float array -> float coverage at 1x."""
    h, w = a.shape[0] // SS, a.shape[1] // SS
    return a.astype(np.float32).reshape(h, SS, w, SS).mean((1, 3))


def up(a):
    """1x -> 3x (nearest)."""
    return np.repeat(np.repeat(a, SS, axis=0), SS, axis=1)


def shift_down(b, d):
    o = np.zeros_like(b)
    o[d:] = b[:-d]
    return o


def shift_up(b, d):
    o = np.zeros_like(b)
    o[:-d] = b[d:]
    return o


def drop_small(mask, minarea, structure=None):
    """Remove 8-connected islands of `mask` smaller than minarea px."""
    lab, n = ndimage.label(mask, structure=np.ones((3, 3), bool) if structure is None else structure)
    if not n:
        return mask
    area = ndimage.sum(np.ones_like(lab), lab, index=np.arange(1, n + 1))
    return mask & np.isin(lab, np.nonzero(area >= minarea)[0] + 1)


def runs(mask, hy, tau, split_flat=False):
    """Vertical runs of `mask` (per column), split where the height jumps by more than tau (and, with split_flat,
    where a sloped run meets a level strip below it: a pyramid roof standing on its flat ledge ends at the ledge).
    Returns (top, bottom) row index arrays (valid where mask)."""
    h, w = mask.shape
    d = np.diff(hy, axis=0)
    dh = np.abs(d)
    cont = mask[1:] & mask[:-1] & (dh < tau)          # pixel y+1 continues the run of pixel y
    if split_flat:
        sl = np.zeros_like(dh, bool)
        # at least 3 px above that fall towards the viewer (a bevel along a flat top is 1 – 2 px; a roof face turned
        # away rises towards the ridge instead), 2 px level below
        # – the sloped pixels belong to the run itself (a wall face above the run's top is no slope of it)
        sl[3:-2] = (d[:-5] < -0.0015) & (d[1:-4] < -0.0015) & (d[2:-3] < -0.0015) & (dh[4:-1] < 0.0004) & \
            (dh[5:] < 0.0004) & cont[:-5] & cont[1:-4] & cont[2:-3]
        cont &= ~sl
    c_up = np.zeros_like(mask)
    c_up[1:] = cont
    c_dn = np.zeros_like(mask)
    c_dn[:-1] = cont
    rows = np.arange(h)[:, None]
    start = mask & ~c_up
    end = mask & ~c_dn
    top = np.maximum.accumulate(np.where(start, rows, -1), axis=0)
    bot = np.minimum.accumulate(np.where(end, rows, h)[::-1], axis=0)[::-1]
    return top, bot


def run_len(mask):
    """Length of the vertical run of `mask` every pixel belongs to (0 outside)."""
    h = mask.shape[0]
    rows = np.arange(h)[:, None]
    c_up = np.zeros_like(mask)
    c_up[1:] = mask[1:] & mask[:-1]
    c_dn = np.zeros_like(mask)
    c_dn[:-1] = c_up[1:]
    top = np.maximum.accumulate(np.where(mask & ~c_up, rows, -1), axis=0)
    bot = np.minimum.accumulate(np.where(mask & ~c_dn, rows, h)[::-1], axis=0)[::-1]
    return np.where(mask, bot - top + 1, 0)


def surfaces(mask, hy, top, tau):
    """Surfaces = vertical runs joined with their horizontal neighbours where the height is continuous.
    Returns (label per pixel 1..n, 0 outside; n)."""
    h, w = mask.shape
    rows = np.arange(h)[:, None]
    start = mask & (top == rows)
    n = int(start.sum())
    if not n:
        return np.zeros((h, w), np.int32), 0
    sid = (np.cumsum(start.ravel()).reshape(h, w) * start).astype(np.int64)
    run_id = np.where(mask, sid[np.clip(top, 0, h - 1), np.arange(w)[None, :]], 0)
    link = mask[:, :-1] & mask[:, 1:] & (np.abs(hy[:, :-1] - hy[:, 1:]) < tau)
    a, b = run_id[:, :-1][link] - 1, run_id[:, 1:][link] - 1
    k, lab = connected_components(coo_matrix((np.ones(len(a), np.int8), (a, b)), shape=(n, n)), directed=False)
    return np.where(mask, lab[np.maximum(run_id - 1, 0)] + 1, 0).astype(np.int32), k


def style_for(entry):
    kind, sid = entry["kind"], entry["id"]
    st = dict(flat_only=False, lip=(3, 6), plate=1.0, sites=False, nonplate_strength=1.0, erode=0, roof=False,
              band_frac=0.0)
    if kind == "vehicle":
        st.update(flat_only=True, lip=None)
    elif kind == "overlay":
        st.update(flat_only=True, lip=(2, 3))
        if sid.startswith("o-scaffold") or sid.startswith("o-crane"):
            st.update(lip=None, erode=2)
        if sid.startswith("o-site") or sid.startswith("o-ruin"):
            st.update(sites=True)                     # rule G: the plate's snow = the ground's (C had 0.92)
    elif kind == "terrain":
        st.update(lip=None)
        if sid == "t-plaza":
            st.update(plate=0.86)
        if sid == "t-lot":
            st.update(plate=0.80)
    if kind in ("building", "decoration", "seasonal"):
        st.update(roof=True)                          # rule R: roofs (parks have none – rocks, basins keep C's caps)
    if kind in ("decoration", "seasonal"):
        st.update(band_frac=0.28)                     # small roofs: the band grows to 28 % of the roof's typical depth
    return st


class Ctx:
    def __init__(self, passes, render, out, ana=None):
        self.passes, self.out, self.ana = passes, out, ana
        self.cat = json.load(open(os.path.join(SPR, "catalog.json")))
        rcat_path = os.path.join(render, "catalog.json")
        self.rcat = {e["id"]: e for e in json.load(open(rcat_path))} if os.path.exists(rcat_path) else {}
        self.offsets = {}
        frames = [e for e in self.cat if re.match(r"o-crane-\d\d$", e["id"])]
        nat = [self.rcat[e["id"]] for e in frames if e["id"] in self.rcat]
        if nat and len(nat) == len(frames):
            # exactly tools/render/align_frames.py: every frame is pasted at the shared anchor of the padded canvas
            left = max(e["anchor"][0] * e["size"][0] for e in nat)
            top = max((1 - e["anchor"][1]) * e["size"][1] for e in nat)
            for e in nat:
                self.offsets[e["id"]] = (int(round(left - e["anchor"][0] * e["size"][0])),
                                         int(round(top - (1 - e["anchor"][1]) * e["size"][1])))


def load(path, mode="RGBA"):
    return np.asarray(Image.open(path).convert(mode))


def load_passes(ctx, stem, H, W, off):
    ox, oy = off
    P = {}
    for name, k in (("light", 1), ("ma", SS), ("mb", SS), ("mc", SS), ("mh", 1)):
        a = load(os.path.join(ctx.passes, stem + "." + name + ".png"))
        if a.shape[:2] != (H * k, W * k):
            assert oy * k + a.shape[0] <= H * k and ox * k + a.shape[1] <= W * k, f"{stem}.{name}: {a.shape[:2]}"
            o = np.zeros((H * k, W * k, 4), a.dtype)
            o[oy * k:oy * k + a.shape[0], ox * k:ox * k + a.shape[1]] = a
            a = o
        P[name] = a
    return P


# ───────────────────────── roads (rule Rd) ─────────────────────────
DIRS = {"N": (0.0, -1.0), "E": (1.0, 0.0), "S": (0.0, 1.0), "W": (-1.0, 0.0)}


def road_band(entry, H, W, y_r, rng, zebra_s=None):
    """The windrow at 3x: a boolean 3x mask of the band (before restricting to the road surface) and its lower edge.
    World coordinates come from the catalog anchor and the asphalt height y_r."""
    ox = entry["anchor"][0] * W
    oy = (1 - entry["anchor"][1]) * H
    ys = (np.arange(H * SS) + 0.5) / SS
    xs = (np.arange(W * SS) + 0.5) / SS
    a = ((xs - ox) / HALF_W)[None, :]                    # x − z
    b = ((ys[:, None] - oy + y_r * KY) / HALF_H)        # x + z
    X = (a + b) / 2
    Z = (b - a) / 2
    con = entry.get("connects") or ""
    band = np.zeros((H * SS, W * SS), bool)
    wtab = np.random.RandomState(rng.randint(1 << 30))   # the width / offset wobble tables of this tile
    otab = np.random.RandomState(rng.randint(1 << 30))
    gn = rng.rand(4)                                      # wheel gaps (straights) / arm lengths (junctions)
    wn = wtab.rand(4096)
    on = otab.rand(4096)
    fwn = wtab.rand(4096)                                 # fine wobble of the two edges (C's hand)
    fon = otab.rand(4096)

    def table(tab, s, cell=0.13):
        u = np.clip(np.asarray(s, np.float64) / cell, 0, 4094)
        i = u.astype(int)
        f = u - i
        f = f * f * (3 - 2 * f)
        return tab[i] * (1 - f) + tab[i + 1] * f

    def profile(s, s_edge_dist, phase=0.0, cell=0.13):
        """width / offset along an arm; s_edge_dist = distance to the nearest continuing edge (world); `cell` = the
        length of the slow wobble (a junction's short arm uses a shorter one, or it comes out a smooth sausage)."""
        k = np.clip((s_edge_dist - JOIN) / JOIN_BLEND, 0, 1)
        k = k * k * (3 - 2 * k)
        w = W9 * (1 + k * 0.34 * (table(wn, s + phase, cell) - 0.5))     # 9 px ± 1.5 px, slowly
        o = k * 0.0105 * (table(on, s + phase, cell) - 0.5) * 2          # ± 1.3 px, slowly
        # + a quick wobble of each edge (about ± 0.5 px every few px); the band stays 7 – 11 px wide
        w = np.clip(w + k * 0.0090 * (table(fwn, s + phase, 0.035) - 0.5) * 2, 7 / 128, 11 / 128)
        o = o + k * 0.0045 * (table(fon, s + phase, 0.035) - 0.5) * 2
        return w, o

    def piece(s, d, w, o, a, b, tip_a, tip_b):
        """the band for a <= s <= b; an end that is not a tile edge is a soft, elongated round tip."""
        hw = w / 2
        rt = 1.4 * hw
        f = np.ones_like(s)
        if tip_b:
            u = (s - (b - rt)) / rt
            f = np.minimum(f, np.where(u > 0, np.sqrt(np.clip(1 - u * u, 0, 1)), 1.0))
        if tip_a:
            u = ((a + rt) - s) / rt
            f = np.minimum(f, np.where(u > 0, np.sqrt(np.clip(1 - u * u, 0, 1)), 1.0))
        return (s >= a) & (s <= b) & (np.abs(d - o) <= hw * f)

    def seg(m, inward, s_end, tip, gaps=(), phase=0.0, cell=0.13):
        """band along the line from the edge midpoint m in direction `inward`, for 0 <= s <= s_end (a round tip at
        s_end when `tip`); the wheel gaps cut it into pieces with round ends."""
        px, pz = X - m[0], Z - m[1]
        s = px * inward[0] + pz * inward[1]
        d = -px * inward[1] + pz * inward[0]
        edge_d = np.minimum(s, (1.0 - s) if not tip else 9.0)
        w, o = profile(np.clip(s, 0, None), edge_d, phase, cell)
        inside = np.zeros(s.shape, bool)
        a0, ta = -0.02, False
        for g0, g1 in gaps:
            inside |= piece(s, d, w, o, a0, g0, ta, True)
            a0, ta = g1, True
        inside |= piece(s, d, w, o, a0, s_end if tip else s_end + 0.02, ta, tip)
        return inside

    sides = [c for c in "NESW" if c in con]
    if len(sides) == 2 and (set(sides) in ({"N", "S"}, {"E", "W"})):
        a_, b_ = sides
        m = (0.5 * DIRS[a_][0], 0.5 * DIRS[a_][1])
        inward = (-DIRS[a_][0], -DIRS[a_][1])
        gaps = []
        if zebra_s is not None:                            # pedestrian crossing: two arms with tips before the zebra
            z0, z1 = zebra_s
            band |= seg(m, inward, z0 - 0.05, True)
            m2 = (0.5 * DIRS[b_][0], 0.5 * DIRS[b_][1])
            in2 = (-DIRS[b_][0], -DIRS[b_][1])
            band |= seg(m2, in2, 1.0 - z1 - 0.05, True, phase=2.3)
        else:
            ng = 1 + int(gn[0] < 0.5)                      # one or two wheel gaps, away from the joins
            for i in range(ng):
                c = 0.30 + 0.40 * gn[1 + i] if ng == 1 else (0.28 + 0.16 * gn[1 + i]) + 0.28 * i
                ln = 0.05 + 0.025 * gn[3]                  # 7 – 11 px of bare asphalt between two round ends
                gaps.append((c - ln / 2, c + ln / 2))
            band |= seg(m, inward, 1.0, False, gaps)
    elif len(sides) == 2:                                  # a bend: a quarter arc around the shared corner
        a_, b_ = sides
        cx = 0.5 * (DIRS[a_][0] + DIRS[b_][0])
        cz = 0.5 * (DIRS[a_][1] + DIRS[b_][1])
        R = 0.5
        rr = np.sqrt((X - cx) ** 2 + (Z - cz) ** 2)
        ma = np.array([0.5 * DIRS[a_][0] - cx, 0.5 * DIRS[a_][1] - cz])
        ang = np.arctan2(Z - cz, X - cx) - np.arctan2(ma[1], ma[0])
        ang = np.abs((ang + np.pi) % (2 * np.pi) - np.pi)
        s = ang * R                                        # arc length from the a-side edge
        total = np.pi / 2 * R
        w, o = profile(s, np.minimum(s, total - s))
        band |= (np.abs(rr - R - o) <= w / 2) & (s <= total + 0.02)
    elif len(sides) == 1:                                  # dead end: from the open edge to before the closed end
        c = sides[0]
        band |= seg((0.5 * DIRS[c][0], 0.5 * DIRS[c][1]), (-DIRS[c][0], -DIRS[c][1]), 0.44, True)
    else:                                                  # T-junctions and the crossroad: arms with round tips,
        for i, c in enumerate(sides):                      # each its own length (the plough turned differently)
            band |= seg((0.5 * DIRS[c][0], 0.5 * DIRS[c][1]), (-DIRS[c][0], -DIRS[c][1]),
                        0.5 - R_JUNCTION + W9 / 2 - 0.06 * gn[i], True, phase=1.7 * (i + 1), cell=0.05)
    return band


# ───────────────────────── sites (rule S) ─────────────────────────
def site_patches(entry, H, W, y_p, rng):
    """2 – 4 trodden patches of bare soil near the middle of the plate (3x coverage mask)."""
    fw, fd = entry["footprint"]
    ox = entry["anchor"][0] * W
    oy = (1 - entry["anchor"][1]) * H
    ys = (np.arange(H * SS) + 0.5) / SS
    xs = (np.arange(W * SS) + 0.5) / SS
    a = ((xs - ox) / HALF_W)[None, :]
    b = ((ys[:, None] - oy + y_p * KY) / HALF_H)
    X = (a + b) / 2
    Z = (b - a) / 2
    n = 2 + int(rng.rand() * 2.999)
    if fw * fd >= 8:                                      # a big plate (2x4, 4x4) with only two patches looks empty
        n = max(n, 3)
    soil = np.zeros((H * SS, W * SS), bool)
    fits = True
    small = min(fw, fd, 3)                                # a 4x4 plate's patches as big as a 3x3 one's (else a third
                                                          # one never fits between the first two)
    placed = []
    for i in range(n):
        r0 = small * (0.09 + 0.05 * rng.rand())
        for _ in range(40):                               # apart from the patches already placed (they stay separate)
            cx = fw * 0.56 * (rng.rand() - 0.5)
            cz = fd * 0.56 * (rng.rand() - 0.5)
            fits = all(np.hypot(cx - px, cz - pz) > 1.8 * (r0 + pr) for px, pz, pr, _ in placed)
            if fits:
                break
        if not fits and len(placed) >= 2:
            continue
        placed.append((cx, cz, r0, (rng.rand(), rng.rand(), rng.rand() * 6.283)))
    # on a long plate the patches never all sit in one half: the last one that can moves to the mirror position
    if fw != fd and len(placed) >= 2:
        ax = 0 if fw > fd else 1
        if all(p[ax] > 0 for p in placed) or all(p[ax] < 0 for p in placed):
            for j in reversed(range(len(placed))):
                q = list(placed[j])
                q[ax] = -q[ax]
                if all(np.hypot(q[0] - p[0], q[1] - p[1]) > 1.8 * (q[2] + p[2])
                       for k, p in enumerate(placed) if k != j):
                    placed[j] = tuple(q)
                    break
    # on a square plate they never all sit left or right of the screen's middle (x - z): the last one that can moves
    # to the mirror position across it (x <-> z)
    if fw == fd and len(placed) >= 2:
        if all(p[0] - p[1] > 0 for p in placed) or all(p[0] - p[1] < 0 for p in placed):
            for j in reversed(range(len(placed))):
                q = (placed[j][1], placed[j][0]) + tuple(placed[j][2:])
                if all(np.hypot(q[0] - p[0], q[1] - p[1]) > 1.8 * (q[2] + p[2])
                       for k, p in enumerate(placed) if k != j):
                    placed[j] = q
                    break
    if entry["id"] == "o-ruin-1":     # the walls and rubble hide the others: a second patch in the open front corner
        placed.append((0.32, -0.02, 0.11, (0.4, 0.7, 2.0)))   # fixed values: no RNG draw, no other sprite changes
    for cx, cz, r0, (k1, k2, ph) in placed:
        ex = 0.8 + 0.5 * k1                               # elongation
        rot = k2 * np.pi
        dx, dz = X - cx, Z - cz
        u = dx * np.cos(rot) + dz * np.sin(rot)
        v = -dx * np.sin(rot) + dz * np.cos(rot)
        th = np.arctan2(v, u)
        wob = 1 + 0.16 * np.sin(3 * th + ph) + 0.09 * np.sin(5 * th + 2 * ph) + 0.05 * np.sin(8 * th + 3 * ph)
        rad = np.sqrt((u / ex) ** 2 + (v * ex) ** 2)
        blob = rad <= r0 * wob
        lim = r0 * 1.35 * max(ex, 1 / ex)                 # never closer than 0.08 to the plate's edge
        if abs(cx) + lim > fw / 2 - 0.08 or abs(cz) + lim > fd / 2 - 0.08:
            sc = min((fw / 2 - 0.08 - abs(cx)) / lim, (fd / 2 - 0.08 - abs(cz)) / lim)
            blob = rad <= r0 * wob * max(sc, 0.3)
        soil |= blob
    return soil


# ───────────────────────── the painter ─────────────────────────
def compose(ctx, entry, file_rel, rec, ana=None):
    """Paint one file. `ana` (a dict) receives the 1x analysis masks snow_check.py measures the gates on."""
    stem = file_rel[:-4]
    sid = entry["id"]
    fountain = recipe_has_fountain(rec)
    st = style_for(entry)
    full = load(os.path.join(SPR, file_rel)).astype(np.float32)
    H, W = full.shape[:2]
    P = load_passes(ctx, stem, H, W, ctx.offsets.get(sid, (0, 0)))
    base = full
    light, ma, mb, mc, mh = P["light"].astype(np.float32), P["ma"], P["mb"], P["mc"], P["mh"]
    seed_id = re.sub(r"-\d\d$", "", sid)
    rng = np.random.RandomState(zlib.crc32(seed_id.encode()) & 0x7FFFFFFF)

    A3 = ma[..., 3] > 127
    up3 = (ma[..., 0] > 127) & A3
    plate3 = (ma[..., 1] > 127) & A3
    sign3 = (ma[..., 2] > 127) & A3
    flat3 = (mb[..., 0] > 127) & A3
    water3 = (mb[..., 1] > 127) & A3
    veh3 = A3.copy() if entry["kind"] == "vehicle" else (mb[..., 2] > 127) & A3
    bench3 = (mc[..., 0] > 127) & A3
    nosnow3 = (mc[..., 1] > 127) & A3
    fol3 = (mc[..., 2] > 127) & A3
    I3 = np.ones((3, 3), bool)
    plate3 = ndimage.binary_dilation(plate3, I3) & A3 & ~sign3 & ~nosnow3   # clean side strips of tiles
    geom = down(A3)

    hv = mh[..., 3] > 127
    hy = np.where(hv, (mh[..., 0].astype(np.float32) * 256 + mh[..., 1]) / 65535.0 * 8.0 - 0.25, np.nan)
    hy_f = np.where(hv, hy, -9.0)                     # finite stand-in for comparisons (no geometry = far below)
    pid = np.where(hv, mh[..., 2], 0)
    keep1x = np.isin(pid, kept_parts(sid, rec))
    for part, top_y in table_parts(sid, rec):
        keep1x |= (pid == part) & (hy_f < top_y)
    keep3 = up(keep1x)
    nosnow3 = nosnow3 | (keep3 & A3)
    # smoothed vertex normals make the upper part of some long vertical faces (window frames, pillars) look up-facing
    # in the shader mask; the height pass knows better: down a screen column a wall loses 1/KY per px, a flat top 0.
    r0 = np.zeros_like(hy_f)
    r1 = np.zeros_like(hy_f)
    r0[1:] = (hy_f[:-1] - hy_f[1:]) * KY
    r1[:-1] = (hy_f[:-1] - hy_f[1:]) * KY
    wallish = hv & (r0 > 0.85) & (r0 < 1.3) & (r1 > 0.85) & (r1 < 1.3)
    up3 = up3 & ~up(wallish)

    r, g, b, a = base[..., 0], base[..., 1], base[..., 2], base[..., 3]
    lum_b = (r + g + b) / 3
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    sat_b = mx - mn

    # foliage = foliage parts in a green hue (trunks, planter boxes follow the normal rules)
    hue = np.degrees(np.arctan2(np.sqrt(3) * (g - b), 2 * r - g - b)) % 360
    green = (hue > 70) & (hue < 190) & (sat_b > 0.16 * np.maximum(mx, 1)) & (mx > 40)
    F1 = (down(fol3) > 0.5) & green & hv
    bush1 = np.zeros_like(F1)
    if entry["kind"] == "building" and sid not in NO_MESH_BUSH:
        # rule T for the bushes modelled into a building's own mesh (entrances, planters of building-j, house-b / -g):
        # green, dome-shaped blobs standing on the ground (a green roof, awning or trim is higher up)
        cand = green & hv & ~F1 & (a > 200) & (down(plate3 | sign3 | nosnow3) < 0.5) & (down(veh3) == 0)   # never a vehicle
        if sid in TOWN18:
            cand &= hy_f > (0.14 if sid == "l3-observatory" else LAWN_TOP)    # its lawn has a mound
        lab, nb = ndimage.label(cand, I3)
        if nb:
            idx = np.arange(1, nb + 1)
            sz = ndimage.sum(cand, lab, idx)
            lo = ndimage.minimum(hy_f, lab, idx)
            hi = ndimage.maximum(hy_f, lab, idx)
            ok = (sz >= 30) & (lo < BUSH_H[0]) & (hi < BUSH_H[1]) & (hi - lo >= BUSH_DH)
            bush1 = np.concatenate([[False], ok])[lab]
            F1 = F1 | bush1
    F3 = (fol3 | (up(bush1) & ~plate3 & ~sign3)) & up(F1) & A3

    # ---- C's irregular but crisp edge: a smooth integer displacement of the 3x masks (about ±1 px)
    h3, w3 = A3.shape
    ndx = smooth_noise(h3, w3, 15, rng)
    ndy = smooth_noise(h3, w3, 15, rng)
    dx = np.rint((ndx - 0.5) * 2 * 3.2).astype(np.int32)
    dy = np.rint((ndy - 0.5) * 2 * 3.2).astype(np.int32)
    del ndx, ndy
    yy, xx = np.mgrid[0:h3, 0:w3]
    wy = np.clip(yy + dy, 0, h3 - 1)
    wx = np.clip(xx + dx, 0, w3 - 1)
    del yy, xx, dx, dy

    special = veh3 | bench3
    src3 = flat3 if st["flat_only"] else up3
    normal3 = src3 & ~plate3 & ~sign3 & ~special & ~nosnow3 & ~F3
    sliver1 = np.zeros(geom.shape, bool)
    ledge1 = np.zeros(geom.shape, bool)
    if not st["flat_only"]:
        # rule F: frames, jambs, mullions narrower than ~3 px get no snow at all; sills and ledges >= 3 px keep it
        # the depth is judged on the strip's mean over 3 px along the row: a ledge right at the limit has columns of
        # 6 and 7 sub-px in turn (the pixel staircase) and must not come out as a dotted line – all of it or none
        rl_i = np.where(normal3, run_len(normal3), 0)
        rl = rl_i.astype(np.float32)
        k9 = np.ones((1, 9), np.float32)
        rl_m = ndimage.convolve(rl, k9, mode="constant") / np.maximum(
            ndimage.convolve(normal3.astype(np.float32), k9, mode="constant"), 1.0)
        wide3 = normal3 & (rl_m >= SLIVER) & (run_len(normal3.T).T >= SLIVER)
        # a floor band / cornice that runs along a facade is a ledge as a whole, decided once for the whole strip: all
        # of it keeps C's cap, never every other stretch (the hospital's bands are 6 – 8 sub-px deep in turn – the
        # pixel staircase – and came out capped on one floor, bare on the next). A frame's top is short, a jamb or a
        # mullion is upright (its strip is deep, not long), so they stay with the per-pixel rule above.
        strip3 = normal3 & (rl_i <= LEDGE_DEPTH)
        lab, n = ndimage.label(strip3, I3)
        if n:
            objs = ndimage.find_objects(lab)
            wid = np.array([(o[1].stop - o[1].start) / SS for o in objs])
            half_deep = ndimage.mean(rl_i >= LEDGE_MIN, lab, np.arange(1, n + 1)) >= 0.5   # the median reaches it
            ok = (wid >= LEDGE_LEN) & half_deep
            ledge3 = np.concatenate([[False], ok])[lab] & (rl_i >= SS)
            wide3 |= ledge3
            ledge1 = down(ledge3) > 0.3
        wide3 = drop_small(wide3, SPECK)   # a frame's corner left alone: a speck, not a cap
        sliver1 = down(normal3 & ~wide3) > 0.5
        normal3 = wide3
    elif st["erode"]:
        normal3 = ndimage.binary_erosion(normal3, I3, iterations=st["erode"])
    warped = normal3[wy, wx] & A3 & ~sign3 & ~plate3 & ~special & ~F3
    holes = normal3 & ~warped
    if holes.any():                                    # the warp must not leave specks / dotted lines in the snow
        thick = ndimage.binary_opening(holes, np.ones((4, 4), bool))
        warped = warped | (holes & ~thick)

    # ---- rule R: roof rims. Up-facing surfaces in vertical runs; a run whose lower end drops away is "free".
    U1 = (down(up3 & ~plate3 & ~sign3 & ~nosnow3 & ~special & ~water3) > 0.5) & ~F1 & hv
    H_, W_ = U1.shape
    cols = np.arange(W_)[None, :]
    band3 = np.zeros_like(A3)
    clear3 = np.zeros_like(A3)
    rim1 = np.zeros((H_, W_), bool)
    occl_end = np.zeros((H_, W_), bool)
    band_bot = np.full((H_, W_), -1, np.int32)
    slab = np.zeros((H_, W_), np.int32)
    roof_s = np.zeros((H_, W_), bool)
    med_l = np.zeros((H_, W_), np.float32)
    if U1.any():
        def free_ends(top, bot):
            """pixels of runs whose lower end drops away (the next pixel below vs the run's own trend: a plane tilted
            away rises towards the viewer)"""
            topc_, botc_ = np.clip(top, 0, H_ - 1), np.clip(bot, 0, H_ - 1)
            h_e = hy_f[botc_, cols]
            h_e1 = hy_f[np.maximum(botc_ - 1, topc_), cols]
            h_f = np.where(botc_ + 1 < H_, hy_f[np.clip(botc_ + 1, 0, H_ - 1), cols], -9.0)
            return U1 & ~(h_f > h_e + 1.5 * np.maximum(h_e - h_e1, 0) + TAU_RISE), botc_

        top, bot = runs(U1, hy_f, TAU_SURF)
        topc = np.clip(top, 0, H_ - 1)
        free, botc = free_ends(top, bot)
        occl_end = U1 & ~free & (np.arange(H_)[:, None] == botc)
        # a wall rising above the run's top (2 px up: a wall gains ~0.013 there)
        t2 = np.clip(topc - 2, 0, H_ - 1)
        h_t = np.where(topc - 2 >= 0, hy_f[t2, cols], -9.0)
        h_0, h_1 = hy_f[topc, cols], hy_f[np.minimum(topc + 1, botc), cols]
        rise = h_t > h_0 + 3.0 * np.maximum(h_0 - h_1, 0) + TAU_RISE
        L = (bot - top + 1).astype(np.float32)
        # surfaces: a thick one is a roof (bands on its free lower edges, its narrow tips included); a thin one with a
        # wall rising behind it is a ledge / sill (C's cap and lip); a thin raised one without is a crest: long and thin
        # = a rim (parapet top, verge cap: keeps its colour), compact = a chimney / vent top (keeps its cap)
        slab, n = surfaces(U1, hy_f, top, 0.02)
        if n:
            idx = np.arange(1, n + 1)
            area = ndimage.sum(np.ones_like(slab), slab, index=idx)
            nrun = ndimage.sum((U1 & (top == np.arange(H_)[:, None])).astype(np.int32), slab, index=idx)
            thick_ = area / np.maximum(nrun, 1)
            risef = ndimage.mean(rise.astype(np.float32), slab, index=idx)
            freef = ndimage.mean(free.astype(np.float32), slab, index=idx)
            # a wide parapet (a ring round a lower roof): thin-ish, high up, in front of a lower surface (the roof inside)
            h_a = np.where(topc - 1 >= 0, hy_f[np.clip(topc - 1, 0, H_ - 1), cols], -9.0)
            dropin = U1 & (h_a > -1) & (h_a < h_0 - 0.02)
            dropf = ndimage.mean(dropin.astype(np.float32), slab, index=idx)
            hmed = ndimage.median(hy_f, slab, index=idx)      # up on a building – a basin's rim on the ground keeps C's cap
            flat = (ndimage.maximum(hy_f, slab, index=idx) - ndimage.minimum(hy_f, slab, index=idx)) < 0.04
            # a stack of facade ledges (a tower's sunshades, floor after floor): thin, long surfaces of which at least
            # LEDGE_FAMILY near-identical ones lie at different heights are ledges as a family – C's cap and lip on
            # every one. Measured one by one they straddle the roof / ledge limit (9.9 vs 10.4 px deep) and came out
            # as roofs (a band) or rims (bare) at random. Roofs side by side at one height (skylights) are no stack.
            objs = ndimage.find_objects(slab)
            bh = np.array([o[0].stop - o[0].start for o in objs])
            bw = np.array([o[1].stop - o[1].start for o in objs])
            cand = (area >= 150) & (area >= 8 * thick_ * thick_) & (thick_ <= LEDGE_MAX) & (freef > 0.5)
            ledge = np.zeros(n, bool)
            for i in np.nonzero(cand)[0]:
                same = cand & (np.abs(bh - bh[i]) <= 3) & (np.abs(bw - bw[i]) <= 3) & \
                    (np.abs(area - area[i]) <= 0.1 * area[i])
                ledge[i] = len(np.unique(np.round(hmed[same] / 0.05))) >= LEDGE_FAMILY
            parapet = (thick_ < PARAPET) & (dropf > 0.25) & (risef < 0.5) & (freef > 0.5) & \
                (area >= 6 * thick_ * thick_) & (hmed > 0.3) & flat & ~ledge  # level (a pitched roof is not)
            if sid in NO_PARAPET:
                parapet[:] = False
            roofish = (thick_ > SHORT_RUN) & ~parapet & ~ledge
            is_roof = roofish & (hmed >= LOW_SURF)          # a floor under a roof, a plinth, a step: C's cap and lip
            is_rim = ~roofish & (risef < 0.5) & (freef > 0.5) & (area >= 6 * thick_ * thick_) & (area >= 12) & ~ledge
            roof_s = np.concatenate([[False], is_roof])[slab]
            rim1 = np.concatenate([[False], is_rim])[slab]
            if ana is not None:
                ana.update(slab=slab, s_stats=dict(area=area, thick=thick_, rise=risef, free=freef, hmed=hmed,
                                                   roof=is_roof, rim=is_rim, parapet=parapet, ledge=ledge))
            # a small roof's band (decorations) follows its eave: a share of the surface's typical depth, not of
            # every column's own depth (that cut the gazebo's snow along a screen line)
            med_l = np.concatenate([[0.0], ndimage.median(L, slab, index=idx)])[slab]
        # the band: the same runs, but a sloped roof ends where it meets a level strip below it (a pyramid roof on
        # its flat ledge gets its own band; the ledge, a surface of its own run, keeps its colour under its own one)
        bot = runs(U1, hy_f, TAU_SURF, split_flat=True)[1]
        free, botc = free_ends(top, bot)
        roofrun = U1 & free & roof_s & st["roof"] & (sid != "l3-sports-hall-a")   # its steep eave segment is the band
        if sid in ARCHES:                              # another segment of the vault right below: no free edge
            for d in range(2, 8):
                below_u = np.zeros_like(U1)
                below_u[:-d] = (U1 & roof_s)[d:]
                roofrun &= ~below_u[np.clip(botc, 0, H_ - 1), cols]
        if roofrun.any():
            band_px = WIDE_BAND.get(sid, BAND)
            wb = band_px[0] + (band_px[1] - band_px[0]) * noise_at(np.arange(W_ * SS) / SS, 7.0, rng)
            bot3 = up(np.where(roofrun, bot, -10)).astype(np.float32)
            rows3 = ((np.arange(H_ * SS) + 0.5) / SS)[:, None]
            dist = (bot3 + 1.0) - rows3
            wbx = np.maximum(wb[None, :], st["band_frac"] * up(np.where(roofrun, med_l, 0)))
            # a shallow roof (a deep sunshade bar, a dormer) keeps at least half its depth under snow
            wbx = np.minimum(wbx, np.maximum(0.45 * up(np.where(roofrun, L, 0)), 3.0))
            band3 = up(roofrun) & (dist < wbx)
            band3 = band3 | (band3[wy, wx] & up(roofrun))
            # no lone 1 – 2 px columns: a spike of roof colour standing up into the snow (where a dormer's ridge
            # meets the roof) goes, a 1 – 2 px column of snow left across the band (a white drip over the eave) is filled
            k7 = np.ones((1, 7), bool)
            band3 = ndimage.binary_opening(band3, k7)
            band3 |= ndimage.binary_closing(band3, k7) & up(U1 & roof_s)
            if sid in BAND_MIN_W:                      # no lone square of roof colour where a wide band is cut off
                lab, nbd = ndimage.label(band3, np.ones((3, 3), bool))
                narrow = [i + 1 for i, o in enumerate(ndimage.find_objects(lab))
                          if o[1].stop - o[1].start < BAND_MIN_W[sid] * SS]
                band3 &= ~np.isin(lab, narrow)
            band_bot = np.where(roofrun, bot, -1)
            # snow that the warp pushed over a free edge goes too (1 – 2 px under the eave)
            ends = roofrun & (np.arange(H_)[:, None] == botc)
            clear3 = up(shift_down(ends, 1) | shift_down(ends, 2)) & ~up(U1)
        if st["roof"]:
            # the rim's anti-aliased silhouette pixels (not up-facing enough to be in U1) keep its colour too, or its
            # outer edge comes out as a dotted white line
            clear3 |= up(rim1 | (ndimage.binary_dilation(rim1, np.ones((3, 3), bool)) & ~U1))

    # solar panels: compact, very dark patches lying on a roof (their own raised surface or a part of it), much darker
    # than the roof round them, stay clear – the lighter frame bars between their cells included
    panel1 = np.zeros((H_, W_), bool)
    if st["roof"] and roof_s.any():
        cand = U1 & (lum_b < 105) & (sat_b < 60)
        cand = ndimage.binary_closing(cand, np.ones((3, 3), bool)) & U1
        lab, nd = ndimage.label(cand, np.ones((3, 3), bool))
        if nd:
            idx = np.arange(1, nd + 1)
            area = ndimage.sum(cand, lab, idx)
            ring = ndimage.grey_dilation(lab, size=(9, 9)) * (lab == 0) * (U1 & roof_s)   # the roof just round it
            ring_med = ndimage.median(lum_b, ring, idx)
            own_med = ndimage.median(lum_b, lab, idx)
            ring_n = ndimage.sum(ring > 0, ring, idx)
            ok = (area >= 100) & (area <= np.minimum(1500, 0.15 * U1.sum())) & (ring_n >= 2 * np.sqrt(area)) & \
                (own_med < 85) & (own_med < 0.70 * np.nan_to_num(ring_med, nan=0.0))    # a dark grey roof is ~100
            dark = np.concatenate([[False], ok])[lab]
            dark = ndimage.binary_fill_holes(ndimage.binary_closing(dark, np.ones((5, 5), bool))) & U1
            panel1 = ndimage.binary_dilation(dark, iterations=1) & U1
            clear3 |= up(panel1)

    warped = warped & ~band3 & ~clear3 & ~keep3
    if band3.any():                                    # a shard of snow left inside a band (cut off by its wobble) goes
        lab, nw = ndimage.label(warped, I3)
        if nw:
            idx = np.arange(1, nw + 1)
            near = ndimage.maximum(ndimage.binary_dilation(band3, iterations=2), lab, idx) > 0
            shard = (ndimage.sum(warped, lab, idx) < 60) & near
            warped &= ~np.concatenate([[False], shard])[lab]
    if ana is not None:
        ana.update(U1=U1, band=down(band3), clear=down(clear3), rim=rim1, panel=panel1, occl=occl_end,
                   band_bot=band_bot, F1=F1, hy=hy, roof=U1 & roof_s & st["roof"], sliver=sliver1, ledge=ledge1,
                   edge=(band_bot >= 0) & (np.arange(H_)[:, None] == band_bot))

    # ---- rule T: a cap on every crown / pine tier. Crowns are split into tiers where the height jumps down a column
    # (the skirt of the tier above); each tier keeps snow above a height line (a smile-shaped edge on the screen, like
    # Kenney's own snowy trees), green below it.
    fol_snow3 = np.zeros_like(A3)
    if F1.any():
        ftop, fbot = runs(F1, hy_f, TAU_FOL)
        flab, fn = surfaces(F1, hy_f, ftop, TAU_FOL_H)
        idx = np.arange(1, fn + 1)
        tiny = np.concatenate([[False], ndimage.sum(np.ones_like(flab), flab, index=idx) < 20])
        big = F1 & ~tiny[flab]
        stat = np.where(big, flab, 0)                     # a tier's height range from its own body only
        if big.any() and tiny[flab].any():               # slivers at a crown's silhouette (some carry the height of
            near = ndimage.distance_transform_edt(~big, return_distances=False, return_indices=True)
            flab = np.where(F1, flab[near[0], near[1]], 0)   # the ground behind) join the nearest tier
        hmax = np.concatenate([[0], ndimage.maximum(hy_f, stat, index=idx)])
        hmin = np.concatenate([[0], ndimage.minimum(hy_f, stat, index=idx)])
        line = hmax - FOL_FRAC * (hmax - hmin)            # per tier
        qline = ndimage.labeled_comprehension(hy_f, stat, idx, lambda v: np.quantile(v, 1 - FOL_AREA),
                                              np.float64, -9.0)
        line = np.maximum(line, np.concatenate([[0.0], qline]))
        wob = (FOL_WOB * (noise_at(np.arange(W_ * SS) / SS, 2.2, rng) - 0.5) * 2)[None, :] * 0.0062
        fol_snow3 = F3 & (up(hy_f) + wob > up(line[flab]))
        fol_snow3 = fol_snow3[wy, wx] & F3                 # C's hand-drawn edge
        fol_snow3 = ndimage.binary_opening(fol_snow3, np.ones((2, 2), bool)) & F3

    del wy, wx

    # ---- 1x coverages
    S_np3 = warped | fol_snow3
    veh_snow3 = ndimage.binary_erosion(flat3 & veh3 & ~sign3, I3, iterations=3)   # a clean rim of body colour
    bench_snow3 = flat3 & bench3 & ~sign3
    S_np = down(S_np3 | veh_snow3 | bench_snow3)
    S_lip = down(warped)
    S_fol = down(fol_snow3)
    plate_cov = down(plate3)
    plate_up_cov = down(plate3 & up3)
    sign_cov = down(sign3)
    if ana is not None:
        ana.update(sign=sign_cov > 0.99, opaque=geom > 0.5)
    water_cov = down(water3)
    if fountain or sid in OPEN_WATER:
        cyan = (g - r > 45) & (b - g > 8) & (b > 190) & (r < 190)
        water_cov = np.maximum(water_cov, (cyan & (down(up3) > 0.5)).astype(np.float32))
    water_cov = np.clip(water_cov, 0, 1)

    # ---- ground plates / road pieces / terrain (rule G)
    plate_snow = plate_cov.copy()
    asphalt = np.clip((150 - lum_b) / 30.0, 0, 1) * np.clip((62 - sat_b) / 20.0, 0, 1)
    if (asphalt * plate_cov).sum() > 0:
        plate_snow = plate_snow * (1 - asphalt)
        dust = plate_cov * asphalt * 0.20
    else:
        dust = np.zeros((H, W), np.float32)
    if st["sites"]:
        sel = (plate_up_cov > 0.5) & hv
        y_p = float(np.median(hy[sel])) if sel.any() else 0.02
        soil = down(site_patches(entry, H, W, y_p, rng))
        vis = plate_up_cov > 0.5
        pm = (soil > 0.5) & vis
        for _ in range(2):                              # no speckle: islands and holes under MIN_BLOB px
            pm = drop_small(pm, MIN_BLOB)
            pm = ~drop_small(~pm & vis, MIN_BLOB) & vis
        # soft edges: the trodden soil fades into the snow over 2 – 3 px (the patch itself stays whole)
        soilcov = np.clip(ndimage.gaussian_filter(pm.astype(np.float32), 1.1) * 1.25, 0, 1) * vis
        soilcov = np.where(pm, np.maximum(soilcov, 0.6), np.minimum(soilcov, 0.45))
        plate_snow = plate_snow * (1 - soilcov)
    plate_snow = plate_snow * st["plate"] * (1 - water_cov)

    S_np = S_np * (1 - sign_cov) * (1 - water_cov) * (1 - plate_cov) * st["nonplate_strength"]
    S = np.clip(plate_snow + S_np, 0, 1)
    S = np.minimum(S, geom)

    # ---- the snow colour from the light pass (lit top, bluish shade side, deep shade in cast shadows)
    ll = light[..., :3].mean(-1)
    t = np.clip((ll - 176.0) / (255.0 - 176.0), 0, 1) ** 1.6
    col = np.where(t[..., None] > 0.5,
                   SHADE + (LIT - SHADE) * ((t[..., None] - 0.5) * 2),
                   DEEP + (SHADE - DEEP) * (t[..., None] * 2))

    # plate sides (the tile's thickness) in a light shade: where tiles meet, an edge pixel shows the side below it
    side = (plate_cov > 0.5) & (plate_up_cov < 0.5)
    col = np.where(side[..., None], col + 0.6 * (LIT - col), col)

    out = base[..., :3].copy()
    out = out * (1 - dust[..., None]) + DUST * dust[..., None]
    Sc = np.where(geom > 0, np.clip(S / np.maximum(geom, 1e-3), 0, 1), S)   # an anti-aliased edge pixel is all snow
    out = out * (1 - Sc[..., None]) + col * Sc[..., None]

    # ---- rule Rd: the windrow along the centre line and the remnants along the kerbs
    if entry["kind"] in ("road", "road-lit"):
        asph_up = (plate_up_cov > 0.9) & hv
        y_r = float(np.median(hy[asph_up & (asphalt > 0.5)])) if (asph_up & (asphalt > 0.5)).any() else 0.01
        surf = plate_up_cov.copy() * (np.abs(hy_f - y_r) < 0.003)           # the asphalt plane (+ its paint)
        if ana is not None:
            ana.update(y_r=y_r, road=surf > 0.5)
        zebra_s = None
        if (entry.get("connects") or "") in ("NS", "EW") and "crossing" in sid:
            zebra_s = zebra_extent(entry, H, W, y_r, lum_b, surf)
        # the lane marking outside the windrow is dusted like the asphalt (no thin white tail beyond a tip or in a gap)
        lane = lane_zone(entry, H, W, y_r) & (surf > 0.5)
        paint = (surf > 0.5) & (lum_b > np.median(lum_b[surf > 0.5]) + 18)
        lab, npaint = ndimage.label(paint, I3)
        if npaint:                                     # paint that leaves the strip is a crossing's stripe / stop line
            wide_p = ndimage.maximum(~lane, lab, np.arange(1, npaint + 1)) > 0
            lane &= ~ndimage.binary_dilation(np.concatenate([[False], wide_p])[lab])
        out = np.where(lane[..., None], base[..., :3] * 0.8 + DUST * 0.2, out)
        rb3 = road_band(entry, H, W, y_r, rng, zebra_s)
        surf3 = ndimage.binary_dilation(up(surf > 0.5), iterations=3) & plate3   # to the tile's very edge
        rb3 &= surf3
        cov = down(rb3)
        if ana is not None:
            ana.update(rband=cov.astype(np.float16), rband3=rb3)
        lowedge = down(rb3 & ~shift_up(rb3, 4))                             # the lowest ~1.3 px of the ridge
        rcol = col * (1 - np.clip(lowedge / np.maximum(cov, 1e-3), 0, 1)[..., None] * 0.75) + \
            RIDGE * np.clip(lowedge / np.maximum(cov, 1e-3), 0, 1)[..., None] * 0.75
        # kerb remnants: a broken 1 – 3 px line of snow on the asphalt along every raised kerb / pavement
        kerb = hv & (hy_f > y_r + 0.004) & (plate_cov > 0.5)
        dk = ndimage.distance_transform_edt(~kerb)
        kn = smooth_noise(H, W, 6, rng)
        reach = np.clip(4.2 * kn - 1.3, 0, 3.0)
        reach = np.where(reach < 1.5, 0.0, reach)          # a remnant is at least 1 px wide, or it is not there
        rem = (surf > 0.5) & (asphalt > 0.5) & (dk <= reach + 0.5) & (dk > 0) & (cov < 0.05)
        rem = drop_small(rem, 8)                            # no lone dots along the stepped kerb line
        rem_cov = rem * np.clip(reach - dk + 1.0, 0, 1) * 0.85
        # the snow lies against the kerb: its dark face behind a remnant is covered too (else a dark 1 px "eye"
        # between the pavement's snow and the remnant reads as a ring)
        face = kerb & (asphalt > 0.5) & (plate_up_cov < 0.5) & ndimage.binary_dilation(rem, iterations=2)
        rem_cov = np.maximum(rem_cov, face * 0.85)
        out = out * (1 - rem_cov[..., None]) + col * rem_cov[..., None]
        out = out * (1 - cov[..., None]) + rcol * cov[..., None]
        S = np.maximum(S, np.maximum(cov, rem_cov))

    # rule G: a plate's half-transparent upper rim (it lies over the tile behind it in the town) takes the final colour
    # of the top surface right below it – asphalt stays asphalt, a windrow runs on, snow meets snow without a line
    rimtop = (a > 0) & (a < 250) & (plate_cov > 0) & \
        shift_up((a >= 250) & (plate_up_cov > 0.5) & (sign_cov < 0.2), 1)
    if rimtop.any():
        below = np.zeros_like(out)
        below[:-1] = out[1:]
        out = np.where(rimtop[..., None], below, out)

    # ---- ice
    ice_t = 0.92 + 0.08 * t
    ice = (base[..., :3] * 0.30 + ICE * 0.70) * ice_t[..., None]
    wb_ = water_cov > 0.5
    rim = wb_ & ~ndimage.binary_erosion(wb_, iterations=1)
    ice = np.where(rim[..., None], ice * np.array([0.80, 0.88, 0.95], np.float32), ice)
    glint = wb_ & ndimage.binary_erosion(wb_, iterations=3) & \
        (((np.arange(W)[None, :] + 2 * np.arange(H)[:, None]) % 23) < 2)
    ice = np.where(glint[..., None], np.minimum(ice * 1.06 + 6, 255), ice)
    out = out * (1 - water_cov[..., None]) + np.minimum(ice, 255) * water_cov[..., None]
    alpha = np.maximum(a, np.maximum(S_np * 255, water_cov * a))

    # ---- C's lip: scalloped snow hanging over the lower edges of every snow region (not on plates); rule R limits it
    lipm = np.zeros((H, W), bool)
    if st["lip"]:
        lo_, hi_ = st["lip"]
        B = (S_lip > 0.5) & (plate_cov < 0.5)
        lab, nlab = ndimage.label(B)                   # window sills and other slivers get snow but no lip
        if nlab:
            area = ndimage.sum(B, lab, index=np.arange(1, nlab + 1))
            minarea = 40 if entry["kind"] == "overlay" else 140
            # a floor band between two pilasters is short, but a ledge: it gets its lip like the rest of the band
            on_ledge = ndimage.maximum(ledge1, lab, index=np.arange(1, nlab + 1)) > 0
            B = np.isin(lab, np.nonzero((area >= minarea) | (on_ledge & (area >= 40)))[0] + 1)
        depth = np.rint(lo_ + smooth_noise(1, W, 5, rng)[0] * (hi_ - lo_ + 0.99)).astype(int)
        depth = np.clip(depth, lo_, hi_)
        cap = np.broadcast_to(depth[None, :], (H, W)).copy()
        Bb = B & ~shift_up(B, 1)                       # the lowest snow pixel of every column run
        # over a roof band: C's scallops hang into the band (their own depth), but BAND_KEEP px of pure roof colour
        # + 1 px of the lip's shade always stay above the eave
        below_band = shift_up(band_bot >= 0, 1) | (band_bot >= 0)
        bb_row = np.maximum(shift_up(band_bot, 1), band_bot)
        room = bb_row - np.arange(H)[:, None] - BAND_KEEP - 1
        cap = np.where(Bb & below_band, np.clip(np.minimum(cap, room), 0, hi_), cap)
        cap = np.where(Bb & (occl_end | shift_up(occl_end, 1)), 0, cap)  # a higher wall in front: no lip
        # a band along a steep edge (a tent's front verge, more than 1 px down per px across) gets no lip: hung column
        # by column from a staircase it is a row of white streaks across the band, not a scalloped roll
        Bv = Bb | shift_down(Bb, 1) | shift_up(Bb, 1)
        side = np.zeros_like(Bb)
        side[:, 1:] |= Bv[:, :-1]
        side[:, :-1] |= Bv[:, 1:]
        cap = np.where(Bb & below_band & ~side, 0, cap)
        keep1 = (panel1 | rim1) if st["roof"] else panel1  # roofs: rims keep their colour; ruins' walls keep C's cap
        cap = np.where(Bb & shift_up(keep1, 1), 0, cap)
        for d in range(1, hi_ + 1):
            lipm |= shift_down(Bb & (cap >= d), d)
        lipm &= ~B & ~keep1
        lipm &= ndimage.binary_opening(lipm | B, np.ones((1, 2), bool))  # no lone 1 px columns (ticks) …
        lipm |= ndimage.binary_closing(lipm, np.ones((1, 3), bool)) & ~B & ~keep1 & shift_down(lipm | B, 1)  # … no notches
        # the snow pixel a lip hangs from is full snow (an anti-aliased one left a dotted line above the lip)
        src = Bb & shift_up(lipm, 1)
        out = np.where(src[..., None], col, out)
        lipm &= ~(plate_up_cov > 0.5)
        lipm &= ~(sign_cov > 0.2)
        lipm &= ~(water_cov > 0.3)
        lipm &= ~F1
        lipm &= ~(down(nosnow3) > 0.5)               # never over a flame or a flower
        on_band = (band_bot >= 0)
        under = shift_down(lipm, 1) & ~lipm & ~B
        under |= shift_down(lipm, 2) & ~lipm & ~B & ~shift_down(lipm, 1) & ~on_band
        under &= (geom > 0.5)
        under &= ~(plate_up_cov > 0.5)
        under &= ~(sign_cov > 0.2)                     # signs stay exactly as shipped
        bottom = lipm & ~np.roll(lipm, -1, axis=0)
        bottom[-1] = lipm[-1]
        out = np.where(under[..., None], out * np.array([0.82, 0.86, 0.93], np.float32), out)
        out = np.where(lipm[..., None], LIP_FACE, out)
        out = np.where(bottom[..., None], LIP_LINE, out)
        alpha = np.where(lipm, 255, alpha)

    # ---- the tree caps' own short lip: 1 – 2 px of snow and a blue-grey underside, inside the crown
    if F1.any():
        Fb = (S_fol > 0.5) & ~shift_up(S_fol > 0.5, 1)
        fd_ = 1 + (smooth_noise(1, W, 3, rng)[0] > 0.5).astype(int)
        flip = np.zeros((H, W), bool)
        for d in (1, 2):
            flip |= shift_down(Fb & (fd_[None, :] >= d), d)
        flip &= F1 & ~(S_fol > 0.5)
        fbot = flip & ~shift_up(flip, 1)
        out = np.where(flip[..., None], LIP_FACE * 0.5 + col * 0.5, out)
        out = np.where(fbot[..., None], LIP_LINE, out)

    # ---- the town-name board: a thin cap along the top edge only (the board's face and lettering stay as shipped)
    if sid == "d-sign":
        navy = (base[..., 3] > 200) & (b > r + 25) & (lum_b < 100)
        top_y = np.where(navy.any(0), navy.argmax(0), -1)
        for x in np.nonzero(top_y >= 0)[0]:
            y0 = top_y[x]
            for dy in (0, 1, 2):
                if navy[y0 + dy, x]:
                    out[y0 + dy, x] = LIT if dy < 2 else (LIT + SHADE) / 2
                    alpha[y0 + dy, x] = 255

    # ---- ground shadow (shadow-only pixels of the sprite) becomes a bluish shadow on snow
    sh = (geom < 0.02) & (base[..., 3] > 0) & (water_cov == 0)
    if st["lip"]:
        sh &= ~lipm
    out = np.where(sh[..., None], SHADOW_RGB, out)
    alpha = np.where(sh, base[..., 3], alpha)

    # step 18a: the thin lawn strips between the rocks (bright, yellowish green – bushes and pines are darker or
    # bluer) are snow like the rest of the lawn
    if sid in LAWNS:
        lawn = hv & (down(up3 | plate3) > 0.5) & ~F1 & (sign_cov < 0.2) & (g > 150) & (g - r > 35) & (g - b > 45)
        out = np.where(lawn[..., None], col, out)

    # step 18a: a pitch / court keeps a tint of its own colour under the snow and its lines as blue-grey strokes
    if sid in COURTS:
        ground = hv & (hy_f < 0.075) & (down(up3 | plate3) > 0.5) & (down(veh3) < 0.5) & (sign_cov < 0.2) & ~F1
        surf = drop_small(ground & (sat_b > 60), 60)
        lines = ground & (lum_b > 225) & (sat_b < 50) & ndimage.binary_dilation(surf, iterations=4)
        out = np.where(surf[..., None], col * 0.70 + base[..., :3] * 0.30, out)
        out = np.where(lines[..., None], LIP_LINE * 0.75 + col * 0.25, out)

    # step 18a: the hall of an indoor pool is under its roof – inside it everything stays as in summer
    if sid in INDOOR:
        x0, x1, z0, z1, top_y = INDOOR[sid]
        a_ = (np.arange(W) + 0.5 - entry["anchor"][0] * W) / HALF_W
        b_ = ((np.arange(H) + 0.5 - (1 - entry["anchor"][1]) * H)[:, None] + hy_f * KY) / HALF_H
        X, Z = (a_[None, :] + b_) / 2, (b_ - a_[None, :]) / 2
        inside = hv & (hy_f < top_y) & (X > x0) & (X < x1) & (Z > z0) & (Z < z1)
        out = np.where(inside[..., None], base[..., :3], out)
        alpha = np.where(inside, a, alpha)

    # step 18a: the station's platform canopy keeps a strip of its green edge where the carriage roofs meet it, or the
    # two snowed roofs melt into one white area
    if sid == "l3-station-a":
        train = ndimage.binary_dilation(np.isin(pid, (108, 109, 110)), np.ones((3, 3), bool), iterations=3)
        strip = (pid == 82) & train
        out = np.where(strip[..., None], base[..., :3], out)

    # step 18a: no blob of snow and lip on the pool's edge between the rails of the ladder
    if sid == "l3-pool-outdoor":
        ys_, xs_ = np.nonzero(np.isin(pid, (150, 151)))
        if len(ys_):
            box = np.zeros(geom.shape, bool)
            box[ys_.min():ys_.max() + 3, xs_.min():xs_.max() + 1] = True
            box &= (lum_b > 120) & (b >= r) & (sat_b < 45) & (a > 250)   # coping and rails, never sand or water
            out = np.where(box[..., None], base[..., :3], out)

    # step 18a: the observatory's open slit shows its dark inside as in summer; no green edge is left along the lawn
    if sid == "l3-observatory":
        lawn = ndimage.binary_dilation(pid == 146, np.ones((3, 3), bool), iterations=2) & ~F1 & (sign_cov < 0.2) & \
            (out[..., 1] > out[..., 0] + 4) & (out[..., 1] >= out[..., 2] - 2)
        out = np.where(lawn[..., None], col, out)
        inside = (geom > 0.5) & (lum_b < 30) & (b > r + 10) & (sign_cov < 0.2)
        inside = drop_small(inside, 200)
        inside = ndimage.binary_dilation(inside, np.ones((3, 3), bool)) & (lum_b < 60) & (geom > 0.5)
        out = np.where(inside[..., None], base[..., :3], out)

    return np.dstack([np.clip(out, 0, 255), np.clip(alpha, 0, 255)]).round().astype(np.uint8)


def lane_zone(entry, H, W, y_r, half=0.035):
    """1x mask of the lane marking's strip along the centre line of every arm (± half, world). The marking is paint,
    lighter than the asphalt: C whitened it, and beyond a windrow's tip (or in a wheel gap) it showed as a thin white
    tail – a matchstick; it is dusted like the asphalt instead (the caller keeps a crossing's stripes white)."""
    ox = entry["anchor"][0] * W
    oy = (1 - entry["anchor"][1]) * H
    a = ((np.arange(W) + 0.5 - ox) / HALF_W)[None, :]
    b = ((np.arange(H) + 0.5)[:, None] - oy + y_r * KY) / HALF_H
    X, Z = (a + b) / 2, (b - a) / 2
    sides = [c for c in "NESW" if c in (entry.get("connects") or "")]
    if len(sides) == 2 and set(sides) not in ({"N", "S"}, {"E", "W"}):       # a bend: the quarter arc
        cx = 0.5 * (DIRS[sides[0]][0] + DIRS[sides[1]][0])
        cz = 0.5 * (DIRS[sides[0]][1] + DIRS[sides[1]][1])
        return np.abs(np.sqrt((X - cx) ** 2 + (Z - cz) ** 2) - 0.5) <= half
    zone = np.zeros((H, W), bool)
    for c in sides:
        dxx, dzz = DIRS[c]
        sa = (X - 0.5 * dxx) * -dxx + (Z - 0.5 * dzz) * -dzz
        d = -(X - 0.5 * dxx) * -dzz + (Z - 0.5 * dzz) * -dxx
        zone |= (np.abs(d) <= half) & (sa >= -0.02) & (sa <= 1.02)
    return zone


def zebra_extent(entry, H, W, y_r, lum_b, surf):
    """The extent along the road axis (s from the first connected edge, world units) of a pedestrian crossing."""
    ox = entry["anchor"][0] * W
    oy = (1 - entry["anchor"][1]) * H
    road = surf > 0.5
    ys, xs = np.nonzero(road & (lum_b > np.median(lum_b[road]) + 18))      # paint: lighter than the asphalt
    if not len(xs):
        return None
    a = (xs + 0.5 - ox) / HALF_W
    b = (ys + 0.5 - oy + y_r * KY) / HALF_H
    X, Z = (a + b) / 2, (b - a) / 2
    c = [s for s in "NESW" if s in entry["connects"]][0]
    dxx, dzz = DIRS[c]
    s = (X - 0.5 * dxx) * -dxx + (Z - 0.5 * dzz) * -dzz
    d = -(X - 0.5 * dxx) * -dzz + (Z - 0.5 * dzz) * -dxx
    sel = np.abs(d) > 0.07                            # off the centre line: the stripes, not the lane marking
    if sel.sum() < 20:
        return None
    return float(np.percentile(s[sel], 1)), float(np.percentile(s[sel], 99))


def sign_area(sk_rel, var_rel):
    """Where the shipped variant differs from the shipped Slovak file, dilated 4 px (gate G3's sign area)."""
    a = load(os.path.join(SPR, sk_rel)).astype(np.int16)
    b = load(os.path.join(SPR, var_rel)).astype(np.int16)
    return ndimage.binary_dilation(np.abs(a - b).max(-1) > 0, iterations=4)


def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    Image.fromarray(img, "RGBA").save(path, optimize=True)


def pass_hash(ctx, file_rel):
    """sha1 of everything a file's twin is made from (the shipped PNG + its five passes) – gate G9 compares runs."""
    hsh = hashlib.sha1()
    stem = file_rel[:-4]
    for p in [os.path.join(SPR, file_rel)] + [os.path.join(ctx.passes, stem + "." + k + ".png")
                                             for k in ("light", "ma", "mb", "mc", "mh")]:
        hsh.update(open(p, "rb").read())
    return hsh.hexdigest()


# sha1 of this painter's own source: gate G9 compares two full runs file by file only when the painter is the same
PAINTER = hashlib.sha1(open(os.path.abspath(__file__), "rb").read()).hexdigest()


def write_analysis(ctx, file_rel, ana, inputs):
    if not ctx.ana:
        return
    path = os.path.join(ctx.ana, file_rel[:-4] + ".npz")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    keep = {k: v for k, v in ana.items() if k in ("F1", "roof", "edge", "sliver", "ledge", "sign", "opaque", "road",
                                                       "y_r", "rband", "rband3")}
    np.savez_compressed(path, inputs=np.array(inputs), painter=np.array(PAINTER), **keep)


def do_entry(args):
    ctx, e, rec = args
    ana = {}
    sk = compose(ctx, e, e["file"], rec, ana)
    save(sk, os.path.join(ctx.out, e["file"]))
    h_sk = pass_hash(ctx, e["file"])
    write_analysis(ctx, e["file"], ana, h_sk)
    n = 1
    for key in ("fileEN", "fileCS"):
        if e.get(key):
            ana = {}
            v = compose(ctx, e, e[key], rec, ana)
            area = sign_area(e["file"], e[key])
            v = np.where(area[..., None], v, sk)       # outside the sign area the variant IS the Slovak twin
            save(v, os.path.join(ctx.out, e[key]))
            write_analysis(ctx, e[key], ana, h_sk + pass_hash(ctx, e[key]))
            n += 1
    return e["id"], n


def recipe_has_fountain(rec):
    def walk(p):
        yield p
        for c in p.get("children") or []:
            yield from walk(c)
    return any("fountain" in (q.get("src") or "") for p in rec["parts"] for q in walk(p))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("ids", nargs="*")
    ap.add_argument("--passes", default="build/snow/passes")
    ap.add_argument("--render", default="build/snow/render")
    ap.add_argument("--recipes", default="build/snow/recipes.json")
    ap.add_argument("--out", default="assets/sprites-snow")
    ap.add_argument("--analysis", default="build/snow/analysis", help="'' = none; the masks snow_check.py measures on")
    ap.add_argument("--jobs", type=int, default=4)
    o = ap.parse_args()
    ctx = Ctx(o.passes, o.render, o.out, o.analysis or None)
    recipes = {r["id"]: r for r in json.load(open(o.recipes))}
    only = set(o.ids)
    unknown = only - {e["id"] for e in ctx.cat}
    if unknown:
        sys.exit(f"unknown ids: {sorted(unknown)}")
    jobs = [(ctx, e, recipes[e["id"]]) for e in ctx.cat if not only or e["id"] in only]
    # big sprites first, so the pool ends evenly
    jobs.sort(key=lambda j: -j[1]["size"][0] * j[1]["size"][1])
    total = 0
    if o.jobs > 1:
        with Pool(o.jobs) as pool:
            for _, n in pool.imap_unordered(do_entry, jobs):
                total += n
    else:
        for j in jobs:
            total += do_entry(j)[1]
    print("composed", total, "files into", o.out)


if __name__ == "__main__":
    main()
