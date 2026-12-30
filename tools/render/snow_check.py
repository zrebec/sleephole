#!/usr/bin/env python3
"""Gates G0 – G10 of the snowy sprite set (build 15, step 15b). Prints one table; exits 1 when a gate fails.

usage: python3 tools/render/snow_check.py [--snow assets/sprites-snow] [--analysis build/snow/analysis]
          [--passes build/snow/passes] [--render build/snow/render] [--g0 build/snow/g0] [--prev build/snow/prev]
          [--c-sample <dir>] [--seconds <full run time>]
Normally run by tools/render/make_snow.sh. Needs numpy, scipy, Pillow and tools/render/snow_compose.py (the
analysis masks it writes say where the roofs, crowns, frames, signs and road surfaces are; the gates measure the
painted pixels against the shipped ones there).

  G0  the renderer with SNOW_PASSES unset: catalog.json equal to the shipped one (every id), and the 289 PNGs equal
      to assets/sprites up to the GPU noise the unchanged renderer shows between two runs (<= NOISE_PX pixels a file)
  G1  289 twins, equal pixel size, no catalog.json in the snowy folder
  G2  no new opaque pixel on an outermost row / column that is empty in summer; new opaque pixels <= 8 px from the
      summer silhouette
  G3  sign variants: outside the sign area (variant vs Slovak, dilated 4 px) the snowy variant equals the snowy Slovak
      twin; on the sign itself the twin equals the shipped variant
  G4  crane: pixels static in all 16 shipped frames (and > 6 px from moving ones) are equal in all 16 snowy frames
  G5  trees: every sprite with >= 400 foliage px (tagged trees / bushes / hedges + the bushes inside building meshes)
      has 30 – 65 % snow on its foliage
  G6  roofs: every building >= 50 % roof snow cover (median >= 80 %); >= 1 px of roof colour above >= 70 % of the
      free lower roof edge length (a nearly white summer roof counts its snow colour)
  G7  road joins: at every continuing edge the windrow's centre is <= 1 px from the edge midpoint, width 9 +- 1 px,
      no gap in the last 12 px
  G8  facades (l4-*, l3-hospital): snow on frames / jambs / mullions <= 1.5 % of the opaque area (C's value beside;
      the floor bands the painter keeps whole as ledges are printed apart – they are no slivers)
  G9  determinism: re-composing from the same passes is byte-identical; against the previous full run every file
      whose inputs (shipped PNG + passes) are byte-identical is byte-identical – when the painter's source is the same
      (after a change of snow_compose.py the files it changes are listed apart; the next full run checks them)
  G10 folder <= 13 MB, full run <= 5 min
"""
import argparse
import glob
import json
import os
import re
import sys
import tempfile

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import snow_compose as sc  # noqa: E402

SPR = "assets/sprites"
NOISE_PX = 64           # G0: the unchanged renderer differs from itself by up to ~60 px in a file between two runs
KEYS = ("file", "fileEN", "fileCS")


def files_of(cat):
    return sum(1 for e in cat for k in KEYS if e.get(k))


def load(path):
    return np.asarray(Image.open(path).convert("RGBA")).astype(np.int16)


def snowy(out, base):
    """Pixels the painter turned into snow: changed, light, not warm."""
    d = np.abs(out[..., :3] - base[..., :3]).max(-1)
    o = out[..., :3]
    return (d > 20) & (o.min(-1) >= 140) & (o[..., 2] >= o[..., 0] - 5)


def ana(args, rel):
    return np.load(os.path.join(args.analysis, rel[:-4] + ".npz"))


class Table:
    def __init__(self):
        self.rows, self.failed = [], False

    def add(self, gate, ok, detail):
        ok = ok if isinstance(ok, str) else bool(ok)
        self.rows.append((gate, "PASS" if ok is True else ("FAIL" if ok is False else ok), detail))
        self.failed |= ok is False

    def show(self):
        print()
        print(f"{'gate':5} {'result':7} detail")
        print("-" * 100)
        for g, r, d in self.rows:
            lines = d.split("\n")
            print(f"{g:5} {r:7} {lines[0]}")
            for ln in lines[1:]:
                print(f"{'':13} {ln}")


def g0(args, cat, t):
    if not args.g0 or not os.path.isdir(args.g0):
        t.add("G0", "SKIP", f"no plain render in {args.g0} (a full make_snow.sh run makes one)")
        return
    mine = {e["id"]: e for e in json.load(open(os.path.join(args.g0, "catalog.json")))}
    ship = {e["id"]: e for e in cat}
    cat_bad = sorted(i for i in ship if mine.get(i) != ship[i]) + sorted(set(mine) - set(ship))
    diffs = []
    for e in cat:
        for k in KEYS:
            if e.get(k):
                a, b = load(os.path.join(SPR, e[k])), load(os.path.join(args.g0, e[k]))
                n = -1 if a.shape != b.shape else int((a != b).any(-1).sum())
                if n:
                    diffs.append((n, e[k]))
    worst = max(diffs)[0] if diffs else 0
    ok = not cat_bad and all(0 <= n <= NOISE_PX for n, _ in diffs)
    t.add("G0", ok, f"catalog: {len(ship) - len(cat_bad)}/{len(ship)} entries equal{' – differ: ' + ', '.join(cat_bad[:8]) if cat_bad else ''}\n"
          f"PNGs: {files_of(cat) - len(diffs)}/{files_of(cat)} pixel-identical, {len(diffs)} differ by GPU noise only "
          f"(max {worst} px in a file, limit {NOISE_PX}; the unchanged renderer differs from itself the same way)")


def g1(args, cat, t):
    missing, size = [], []
    n = 0
    for e in cat:
        for k in KEYS:
            if e.get(k):
                n += 1
                p = os.path.join(args.snow, e[k])
                if not os.path.exists(p):
                    missing.append(e[k])
                elif Image.open(p).size != Image.open(os.path.join(SPR, e[k])).size:
                    size.append(e[k])
    extra = sorted(set(os.path.relpath(p, args.snow) for p in glob.glob(os.path.join(args.snow, "**", "*"), recursive=True)
                       if os.path.isfile(p)) - {e[k] for e in cat for k in KEYS if e.get(k)})
    ok = not missing and not size and not extra
    t.add("G1", ok, f"{n - len(missing)}/{n} twins, {len(size)} of another size, extra files: {extra[:5] or 'none'}"
          + (f"\nmissing: {missing[:8]}" if missing else ""))


def g2(args, cat, t):
    bad_edge, bad_far, new_total = [], [], 0
    for e in cat:
        for k in KEYS:
            if not e.get(k):
                continue
            a0 = load(os.path.join(SPR, e[k]))[..., 3]
            a1 = load(os.path.join(args.snow, e[k]))[..., 3]
            for name, s0, s1 in (("top", a0[0], a1[0]), ("bottom", a0[-1], a1[-1]),
                                 ("left", a0[:, 0], a1[:, 0]), ("right", a0[:, -1], a1[:, -1])):
                if not s0.any() and s1.any():
                    bad_edge.append(f"{e[k]}:{name}")
            new = (a0 == 0) & (a1 > 0)
            new_total += int(new.sum())
            if new.any():
                dist = ndimage.distance_transform_edt(a0 == 0)
                far = int((new & (dist > 8)).sum())
                if far:
                    bad_far.append(f"{e[k]} ({far} px)")
    t.add("G2", not bad_edge and not bad_far,
          f"{new_total} new opaque px in all files, {len(bad_far)} files with any > 8 px out, "
          f"{len(bad_edge)} empty border rows / columns touched" +
          (f"\n{(bad_edge + bad_far)[:8]}" if bad_edge or bad_far else ""))


def g3(args, cat, t):
    out_bad, in_bad, info = 0, 0, []
    n = 0
    for e in cat:
        for k in ("fileEN", "fileCS"):
            if not e.get(k):
                continue
            n += 1
            area = sc.sign_area(e["file"], e[k])
            sk = load(os.path.join(args.snow, e["file"]))
            v = load(os.path.join(args.snow, e[k]))
            ship_v = load(os.path.join(SPR, e[k]))
            out_bad += int(((v != sk).any(-1) & ~area).sum())
            board = ana(args, e[k])["sign"] & area
            in_bad += int(((v != ship_v).any(-1) & board).sum())
            other = int(((v != ship_v).any(-1) & area & ~board).sum())
            info.append(f"{os.path.basename(e[k])}: area {int(area.sum())} px, board {int(board.sum())} px, "
                        f"snowed in the area off the board {other} px")
    t.add("G3", out_bad == 0 and in_bad == 0,
          f"{n} variants: outside the sign area {out_bad} px differ from the snowy Slovak twin; on the sign boards "
          f"{in_bad} px differ from the shipped variant\n(the rest of an area is the sign's cast shadow on roofs / "
          f"ground and gets snow – e.g. {info[0] if info else '-'})")


def g4(args, cat, t):
    frames = sorted(e["file"] for e in cat if re.match(r"o-crane-\d\d$", e["id"]))
    S = np.stack([load(os.path.join(SPR, f)) for f in frames])
    N = np.stack([load(os.path.join(args.snow, f)) for f in frames])
    moving = (S != S[0:1]).any(-1).any(0)
    static = ~moving & (ndimage.distance_transform_edt(~moving) > 6) & (S[0, ..., 3] > 0)
    changed = (N != N[0:1]).any(-1).any(0) & static
    t.add("G4", int(changed.sum()) == 0,
          f"{len(frames)} frames, {int(static.sum())} static px, {int(changed.sum())} of them differ between snowy frames")


def g5(args, cat, t):
    rows = []
    for e in cat:
        F = ana(args, e["file"])["F1"]
        if F.sum() < 400:
            continue
        out = load(os.path.join(args.snow, e["file"]))
        base = load(os.path.join(SPR, e["file"]))
        cov = snowy(out, base)[F].mean() * 100
        rows.append((cov, e["id"], int(F.sum())))
    bad = [r for r in rows if not 30 <= r[0] <= 65]
    rows.sort()
    tab = "\n".join(f"{i:28s} foliage {n:6d} px  snow {c:5.1f} %" for c, i, n in rows)
    t.add("G5", not bad, f"{len(rows)} sprites with >= 400 foliage px, cover {rows[0][0]:.1f} – {rows[-1][0]:.1f} %, "
          f"{len(bad)} outside 30 – 65 %\n{tab}")


def g6(args, cat, t):
    rows = []
    for e in cat:
        if e["kind"] != "building":
            continue
        A = ana(args, e["file"])
        roof, edge = A["roof"], A["edge"]
        if roof.sum() < 50:
            continue
        out = load(os.path.join(args.snow, e["file"]))
        base = load(os.path.join(SPR, e["file"]))
        # a roof that is nearly white in summer (the stadium's canopies, #e9e6f2) cannot change by > 20: there the
        # painted snow colour itself counts
        white = (base[..., :3].min(-1) >= 225) & (out[..., :3].min(-1) >= 240) & (out[..., 2] >= out[..., 0] + 6) & \
            (np.abs(out[..., :3] - base[..., :3]).max(-1) > 8)
        cover = (snowy(out, base) | white)[roof].mean() * 100
        same = (np.abs(out[..., :3] - base[..., :3]).max(-1) <= 8) & roof
        ys, xs = np.nonzero(edge)
        ok = 0
        for y, x in zip(ys, xs):
            ok += bool(same[max(0, y - 12):y + 1, x].any())
        ef = ok / len(ys) * 100 if len(ys) else 100.0   # no free lower edge (a parapet all round): nothing to keep
        rows.append((min(cover / 50, ef / 70), e["id"], cover, ef, len(ys)))
    rows.sort()
    med = float(np.median([r[2] for r in rows]))
    bad = [r for r in rows if r[2] < 50 or r[3] < 70]
    tab = "\n".join(f"{i:28s} roof snow {c:5.1f} %  edge with roof colour {ef:5.1f} % of {n} px"
                    for _, i, c, ef, n in rows[:10])
    t.add("G6", not bad and med >= 80,
          f"{len(rows)} buildings: roof snow median {med:.1f} %, {len(bad)} below a limit; the 10 worst:\n{tab}")


def g7(args, cat, t):
    worst_c, worst_w, gaps, n, cols, wrongpaint, drift = 0.0, 0.0, [], 0, 0, 0, 0.0
    detail = []
    for e in cat:
        if e["kind"] not in ("road", "road-lit"):
            continue
        A = ana(args, e["file"])
        y_r, road, cov = float(A["y_r"]), A["road"], A["rband"].astype(np.float32)
        out = load(os.path.join(args.snow, e["file"]))
        base = load(os.path.join(SPR, e["file"]))
        wrongpaint += int(((cov > 0.5) & ~snowy(out, base)).sum())    # the band coverage is what got painted
        band3 = A["rband3"]
        H3, W3 = band3.shape
        ox, oy = e["anchor"][0] * W3 / sc.SS, (1 - e["anchor"][1]) * H3 / sc.SS
        dd = np.arange(-0.2, 0.2, 0.0005)                    # 1/16 px steps across the road
        for c in e["connects"]:
            dx, dz = sc.DIRS[c]
            n += 1
            for s0 in np.arange(0.004, 0.0841, 0.004):      # cross-sections every ~0.6 px in the last 12 px
                X = 0.5 * dx - dx * s0 - (-dz) * dd          # point at distance s0 inward, offset dd across
                Z = 0.5 * dz - dz * s0 + (-dx) * dd
                sx = (X - Z) * sc.HALF_W + ox
                sy = (X + Z) * sc.HALF_H - y_r * sc.KY + oy
                hit = band3[np.clip((sy * sc.SS).astype(int), 0, H3 - 1), np.clip((sx * sc.SS).astype(int), 0, W3 - 1)]
                if not hit.any():
                    gaps.append(f"{e['id']}:{c} at {s0 * 143:.1f} px")
                    continue
                cols += 1
                w_px = hit.sum() * 0.0005 * 128
                c_px = float(dd[hit].mean() * 128)
                if s0 <= 0.0125:                                 # the centre where the tiles meet (first ~2 px)
                    worst_c = max(worst_c, abs(c_px))
                else:                                            # further in a bend's arc leaves the straight line
                    drift = max(drift, abs(c_px))
                    c_px = 0.0
                worst_w = max(worst_w, abs(w_px - 9))
                if abs(c_px) > 1 or abs(w_px - 9) > 1:
                    detail.append(f"{e['id']}:{c} at {s0 * 143:.1f} px: centre {c_px:+.2f} px, width {w_px:.2f} px")
    ok = not gaps and worst_c <= 1 and worst_w <= 1 and wrongpaint == 0
    t.add("G7", ok, f"{n} continuing edges, {cols} cross-sections in their last 12 px (world, every 0.6 px): centre at "
          f"the edge worst {worst_c:.2f} px off the midpoint (12 px in: {drift:.2f} px – a bend's arc), worst width "
          f"error {worst_w:.2f} px (9 px wanted), {len(gaps)} cross-sections without it; "
          f"{wrongpaint} band px not painted as snow" + (("\n" + "\n".join((detail + gaps)[:10])) if detail or gaps else ""))


def g8(args, cat, t, csamp):
    rows = []
    for e in cat:
        if not (e["id"].startswith("l4-") or e["id"] == "l3-hospital"):
            continue
        A = ana(args, e["file"])
        sl, op = A["sliver"], A["opaque"]
        base = load(os.path.join(SPR, e["file"]))
        sn = snowy(load(os.path.join(args.snow, e["file"])), base)
        new = sn[sl].sum() / op.sum() * 100
        led = sn[A["ledge"]].sum() / op.sum() * 100 if "ledge" in A.files else float("nan")
        cp = os.path.join(csamp, e["file"]) if csamp else None
        old = snowy(load(cp), base)[sl].sum() / op.sum() * 100 if cp and os.path.exists(cp) else float("nan")
        rows.append((new, e["id"], old, led))
    rows.sort(reverse=True)
    tab = "\n".join(f"{i:28s} sliver snow {n:5.2f} % of the opaque area   (C: {o:5.2f} %)   long ledges kept whole "
                    f"(floor bands, not counted): {ld:5.2f} %" for n, i, o, ld in rows)
    t.add("G8", all(r[0] <= 1.5 for r in rows), f"{len(rows)} sprites, worst {rows[0][0]:.2f} %\n{tab}")


def g9(args, cat, t):
    # (a) the painter alone: re-compose a few entries from the same passes into a temporary folder
    ids = ["l3-hospital", "o-crane-07", "t-road-crossing-ew", "d-pines", "l1-house-k-b", "o-site-2x4", "v-taxi-sw"]
    tmp = tempfile.mkdtemp(prefix="snowcheck")
    ctx = sc.Ctx(args.passes, args.render, tmp, None)
    recipes = {r["id"]: r for r in json.load(open(args.recipes))}
    by = {e["id"]: e for e in ctx.cat}
    files = []
    for i in ids:
        sc.do_entry((ctx, by[i], recipes[i]))
        files += [by[i][k] for k in KEYS if by[i].get(k)]
    same = sum(open(os.path.join(tmp, f), "rb").read() == open(os.path.join(args.snow, f), "rb").read() for f in files)
    ok_a = same == len(files)
    # (b) against the previous full run
    if args.prev and os.path.isdir(os.path.join(args.prev, "out")):
        ident, noisy, wrong, changed = 0, [], [], []
        for e in cat:
            for k in KEYS:
                if not e.get(k):
                    continue
                f = e[k]
                cur = open(os.path.join(args.snow, f), "rb").read()
                pp = os.path.join(args.prev, "out", f)
                old = open(pp, "rb").read() if os.path.exists(pp) else b""
                if cur == old:
                    ident += 1
                    continue
                cur_a = ana(args, f)
                ci = str(cur_a["inputs"])
                pa = os.path.join(args.prev, "analysis", f[:-4] + ".npz")
                prev_a = np.load(pa) if os.path.exists(pa) else {}
                pi = str(prev_a["inputs"]) if "inputs" in prev_a else ""
                same_painter = "painter" in prev_a and "painter" in cur_a and \
                    str(prev_a["painter"]) == str(cur_a["painter"])
                (noisy if ci != pi else wrong if same_painter else changed).append(f)
        ok_b = not wrong
        b_txt = (f"vs the previous full run: {ident}/{files_of(cat)} byte-identical; {len(noisy)} differ because their passes "
                 f"differ (GPU noise of the renderer){': ' + ', '.join(os.path.basename(x) for x in noisy[:6]) if noisy else ''}; "
                 + (f"{len(changed)} with byte-identical inputs differ because snow_compose.py changed since that run "
                    f"(not comparable – the next full run compares them); " if changed else "")
                 + f"{len(wrong)} differ with byte-identical inputs and the same painter")
    else:
        ok_b, b_txt = True, "no previous full run to compare with (build/snow/prev)"
    t.add("G9", ok_a and ok_b, f"re-composed {same}/{len(files)} files byte-identical from the same passes\n{b_txt}")


def g10(args, t):
    size = sum(os.path.getsize(p) for p in glob.glob(os.path.join(args.snow, "**", "*.png"), recursive=True))
    secs = args.seconds
    ok = size <= 13e6 and (secs is None or secs <= 300)
    t.add("G10", ok, f"folder {size / 1e6:.2f} MB ({size / 2**20:.2f} MiB), limit 13 MB; full run "
          f"{'not timed' if secs is None else f'{secs:.0f} s'}, limit 300 s")


def main():
    ap = argparse.ArgumentParser(description="gates G0 – G10 of the snowy sprite set")
    ap.add_argument("--snow", default="assets/sprites-snow")
    ap.add_argument("--analysis", default="build/snow/analysis")
    ap.add_argument("--passes", default="build/snow/passes")
    ap.add_argument("--render", default="build/snow/render")
    ap.add_argument("--recipes", default="build/snow/recipes.json")
    ap.add_argument("--g0", default="build/snow/g0", help="the plain render of the last full run (G0 is skipped "
                    "only when it does not exist)")
    ap.add_argument("--prev", default=None)
    ap.add_argument("--c-sample", default=None)
    ap.add_argument("--seconds", type=float, default=None)
    args = ap.parse_args()
    cat = json.load(open(os.path.join(SPR, "catalog.json")))
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from snow_review import c_sample_dir
    t = Table()
    g0(args, cat, t)
    g1(args, cat, t)
    if t.failed:
        t.show()
        sys.exit(1)
    g2(args, cat, t)
    g3(args, cat, t)
    g4(args, cat, t)
    g5(args, cat, t)
    g6(args, cat, t)
    g7(args, cat, t)
    g8(args, cat, t, c_sample_dir(args.c_sample))
    g9(args, cat, t)
    g10(args, t)
    t.show()
    print("\nall gates pass" if not t.failed else "\nGATES FAILED")
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
