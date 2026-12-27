#!/usr/bin/env bash
# Builds Valhalla routing tiles for a whole source extract.
#
#   tools/build_valhalla.sh <source.osm.pbf> <out-dir>
#
# Every region cut from one build can be joined on the phone, so routes cross state borders.
# Tiles from different builds must never be mixed: the result can be a wrong route with no error.
# Needs the pinned pyvalhalla from tools/requirements-valhalla.txt on PATH.
set -euo pipefail
SRC=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); OUT=$2
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
valhalla_build_config \
  --mjolnir-tile-dir "$OUT/tiles" --mjolnir-tile-extract "" \
  --mjolnir-admin "$OUT/admins.sqlite" --mjolnir-timezone "" > "$OUT/build.json"
# Country data: without it Valhalla assumes traffic drives on the right.
valhalla_build_admins -c "$OUT/build.json" "$SRC"
test -s "$OUT/admins.sqlite"
valhalla_build_tiles -c "$OUT/build.json" "$SRC"
