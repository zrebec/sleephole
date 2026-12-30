#!/usr/bin/env bash
# The snowy twins of the town sprites (build 15, step 15b) in one command:
#   recipes → render (plain, for gate G0) → render with the analysis passes → paint the snow → gates → review images.
#
# usage (repo root; OUTSIDE the Bash sandbox – inside it ModelIO silently loads empty models):
#   tools/render/make_snow.sh              # all 243 recipes → assets/sprites-snow/ (289 PNGs), gates G0 – G10
#   tools/render/make_snow.sh id [id …]    # redo only these sprites (their passes and twins), then gates + review
#   FRESH=1 tools/render/make_snow.sh      # the same, but the analysis passes are rendered anew even when the
#                                          # renderer and the recipes did not change (they are reused otherwise)
#
# Writes: assets/sprites-snow/ (the twins, no catalog.json – the app reads assets/sprites/catalog.json), and the
# git-ignored scratch build/snow/: recipes.json, render_sprites (compiled), g0/ (plain render), render/ + passes/
# (render with SNOW_PASSES; passes.key = the renderer + recipes they were rendered from), analysis/ (masks the gates measure on), prev/ (the previous full run, gate G9),
# review/ (sheets, pairs, roads-network, demo_town), ground_colour.txt.
# Needs: Xcode's swiftc, Python 3 with numpy, scipy and Pillow, the raw Kenney bundle (git-ignored).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

# ---- recipe sources: every sprite of assets/sprites/catalog.json comes from exactly one of them.
# A source is a JSON file with a list of recipes, or a command that writes such a file to {} (step 15f added the third, 18a the fourth).
RECIPE_SOURCES=(
  "file:tools/render/recipes.json"                                  # 204 recipes (tools/render/make_recipes.py)
  "cmd:python3 tools/render/decorations.py --recipes-only {}"       # the 12 decorations (d-*)
  "cmd:python3 tools/render/seasonal.py --recipes-only {}"          # the 7 Christmas decorations (x-*), step 15f
  "cmd:python3 tools/render/town_buildings.py --recipes-only {}"     # the 20 new buildings, step 18a
)

B=build/snow
OUT=assets/sprites-snow
mkdir -p "$B"
t0=$(date +%s)

echo "== recipes"
parts=()
for i in "${!RECIPE_SOURCES[@]}"; do
  src=${RECIPE_SOURCES[$i]}
  case $src in
    file:*) parts+=("${src#file:}") ;;
    cmd:*)  f="$B/recipes-$i.json"; cmd=${src#cmd:}; eval "${cmd//\{\}/$f}"; parts+=("$f") ;;
    *) echo "bad recipe source: $src" >&2; exit 2 ;;
  esac
done
python3 - "$B/recipes.json" "${parts[@]}" <<'EOF'
import json, sys
out, srcs = sys.argv[1], sys.argv[2:]
recipes = [r for s in srcs for r in json.load(open(s))]
ids = [r["id"] for r in recipes]
assert len(ids) == len(set(ids)), "an id comes from two recipe sources"
json.dump(recipes, open(out, "w"), indent=1, ensure_ascii=False)
print(f"{len(recipes)} recipes from {len(srcs)} sources")
EOF

echo "== renderer"
if [[ ! -x $B/render_sprites || tools/render/render_sprites.swift -nt $B/render_sprites ]]; then
  swiftc -O -o "$B/render_sprites" tools/render/render_sprites.swift
fi

ids=("$@")
if (( ${#ids[@]} )); then
  only=$(IFS=,; echo "${ids[*]}")
  echo "== passes for ${#ids[@]} ids"
  SNOW_PASSES=$B/passes "$B/render_sprites" "$B/recipes.json" "$B/render" "$only" >/dev/null
  echo "== snow"
  python3 tools/render/snow_compose.py --passes "$B/passes" --render "$B/render" --recipes "$B/recipes.json" \
    --out "$OUT" --analysis "$B/analysis" "${ids[@]}"
  check_args=()
else
  echo "== plain render (gate G0)"
  rm -rf "$B/g0"
  "$B/render_sprites" "$B/recipes.json" "$B/g0" >/dev/null
  python3 tools/render/align_frames.py "$B/g0" o-crane-
  # the passes are a cache of the renderer + recipes: the GPU differs from itself by a few edge pixels between two
  # renders, so rendering them anew on every run would change 1 – 3 twins by 1 px each time (the painter itself is
  # deterministic). FRESH=1 renders them anew anyway.
  key=$(cat tools/render/render_sprites.swift "$B/recipes.json" | shasum | cut -d' ' -f1)
  if [[ ${FRESH:-0} == 1 || ! -d $B/passes || ! -d $B/render || ! -f $B/passes.key || $(cat "$B/passes.key") != "$key" ]]; then
    echo "== render with the analysis passes"
    rm -rf "$B/render" "$B/passes" "$B/passes.key"
    SNOW_PASSES=$B/passes "$B/render_sprites" "$B/recipes.json" "$B/render" >/dev/null
    echo "$key" > "$B/passes.key"
  else
    echo "== analysis passes unchanged (same renderer and recipes as their render) – reused; FRESH=1 renders them anew"
  fi
  if [[ -d $OUT && -d $B/analysis ]]; then                # keep the previous full run for gate G9
    rm -rf "$B/prev" && mkdir -p "$B/prev"
    cp -R "$OUT" "$B/prev/out" && cp -R "$B/analysis" "$B/prev/analysis"
  fi
  echo "== snow"
  rm -rf "$OUT" "$B/analysis"
  python3 tools/render/snow_compose.py --passes "$B/passes" --render "$B/render" --recipes "$B/recipes.json" \
    --out "$OUT" --analysis "$B/analysis"
  check_args=(--g0 "$B/g0" --prev "$B/prev" --seconds $(( $(date +%s) - t0 )))
fi

echo "== gates"
status=0
python3 tools/render/snow_check.py --snow "$OUT" --analysis "$B/analysis" --passes "$B/passes" --render "$B/render" \
  --recipes "$B/recipes.json" "${check_args[@]+"${check_args[@]}"}" || status=$?

echo "== review images"
python3 tools/render/snow_review.py --snow "$OUT" --out "$B/review"
echo "ground colour (t-grass-a, flat lit): $(cat "$B/ground_colour.txt")"
echo "total $(( $(date +%s) - t0 )) s"
exit $status
