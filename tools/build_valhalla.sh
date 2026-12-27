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
python3 - "$OUT/admins.sqlite" <<'PY'
import sqlite3, sys
count = sqlite3.connect(sys.argv[1]).execute("select count(*) from admins where admin_level = 2").fetchone()[0]
sys.exit(0 if count else "No country boundary in the source, so driving side would be unknown")
PY
valhalla_build_tiles -c "$OUT/build.json" "$SRC"
