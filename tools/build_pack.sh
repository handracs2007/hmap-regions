#!/usr/bin/env bash
# Builds a region pack zip for HMap.
#
#   tools/regions/build_pack.sh <region-id> <west,south,east,north> <source.osm.pbf> <out-dir>
#
# Example (Lombok, cut from the Geofabrik Indonesia extract):
#   curl -LO https://download.geofabrik.de/asia/indonesia-latest.osm.pbf
#   tools/regions/build_pack.sh lombok 115.75,-9.05,116.80,-8.10 indonesia-latest.osm.pbf out/
#
# Set VALHALLA_DIR (output of build_valhalla.sh for the whole source) and ROUTING_BUILD (an id shared by
# every region cut from that build) to add Valhalla tiles.
#
# Needs: java 17+, osmium-tool, python3, zip, sha256sum, curl. Planetiler and GraphHopper jars are downloaded
# on first use (set PLANETILER_JAR / GRAPHHOPPER_JAR to use your own). Set SKIP_TILES=1 to build
# only the routing graph (used by the quick test, since Planetiler needs many download hosts).
#
# Output: <out-dir>/<region-id>.zip containing tiles.pmtiles, graph/, search.db, meta.json, plus
# <out-dir>/<region-id>.json with the url-less catalogue entry values (size, sha256, data date).
set -euo pipefail

ID=$1; BBOX=$2; SRC=$3; OUT=$4
HERE=$(cd "$(dirname "$0")" && pwd)
PLANETILER_VERSION=${PLANETILER_VERSION:-0.9.1}
GRAPHHOPPER_VERSION=${GRAPHHOPPER_VERSION:-7.0}
CACHE=${CACHE:-$HOME/.cache/hmap-tools}
mkdir -p "$CACHE" "$OUT"
OUT=$(cd "$OUT" && pwd)
SRC=$(cd "$(dirname "$SRC")" && pwd)/$(basename "$SRC")
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

PLANETILER_JAR=${PLANETILER_JAR:-$CACHE/planetiler-$PLANETILER_VERSION.jar}
GRAPHHOPPER_JAR=${GRAPHHOPPER_JAR:-$CACHE/graphhopper-web-$GRAPHHOPPER_VERSION.jar}
[ -f "$GRAPHHOPPER_JAR" ] || curl -fsSL -o "$GRAPHHOPPER_JAR" \
  "https://repo1.maven.org/maven2/com/graphhopper/graphhopper-web/$GRAPHHOPPER_VERSION/graphhopper-web-$GRAPHHOPPER_VERSION.jar"

echo "== Cutting $ID ($BBOX) from $SRC"
osmium extract -b "$BBOX" --strategy=complete_ways --overwrite -o "$WORK/region.osm.pbf" "$SRC"
DATA_DATE=$(osmium fileinfo -g header.option.osmosis_replication_timestamp "$SRC" 2>/dev/null || true)
[ -n "$DATA_DATE" ] || DATA_DATE=$(date -u +%Y-%m-%d)

PACK="$WORK/pack"; mkdir -p "$PACK"

if [ "${SKIP_TILES:-0}" != 1 ]; then
  echo "== Building tiles (Planetiler, OpenMapTiles schema)"
  [ -f "$PLANETILER_JAR" ] || curl -fsSL -o "$PLANETILER_JAR" \
    "https://github.com/onthegomap/planetiler/releases/download/v$PLANETILER_VERSION/planetiler.jar"
  java -Xmx4g -jar "$PLANETILER_JAR" \
    --osm-path="$WORK/region.osm.pbf" --output="$PACK/tiles.pmtiles" \
    --download --force --maxzoom=14 --tmpdir="$WORK/planetiler-tmp"
fi

echo "== Building routing graph (GraphHopper $GRAPHHOPPER_VERSION)"
CFG="$WORK/config"; mkdir -p "$CFG"
sed -e "s#@OSM_PBF@#$WORK/region.osm.pbf#" -e "s#@GRAPH_DIR@#$PACK/graph#" "$HERE/graphhopper.yml" > "$CFG/config.yml"
(cd "$CFG" && java -Xmx4g -jar "$GRAPHHOPPER_JAR" import config.yml)

ROUTING_JSON=""
ROUTING_CONTENTS=""
if [ -n "${VALHALLA_DIR:-}" ]; then
  echo "== Cutting Valhalla tiles"
  python3 "$HERE/cut_valhalla.py" "$VALHALLA_DIR/tiles" "$BBOX" "$PACK/valhalla"
  ROUTING_JSON="\"routingBuild\": \"${ROUTING_BUILD:?}\","
  ROUTING_CONTENTS="\"valhalla/\", "
fi

echo "== Building search index"
python3 "$HERE/build_search.py" "$WORK/region.osm.pbf" "$PACK/search.db"

cat > "$PACK/meta.json" <<JSON
{
  "id": "$ID",
  "bbox": [$(echo "$BBOX" | sed 's/,/, /g')],
  "dataDate": "$DATA_DATE",
  $ROUTING_JSON
  "graphhopper": "$GRAPHHOPPER_VERSION",
  "contents": ["tiles.pmtiles", "graph/", $ROUTING_CONTENTS"search.db", "meta.json"]
}
JSON

echo "== Zipping"
rm -f "$OUT/$ID.zip"
(cd "$PACK" && zip -qr "$OUT/$ID.zip" .)
ZIP="$OUT/$ID.zip"
SHA=$(sha256sum "$ZIP" | cut -d' ' -f1)
SIZE=$(stat -c %s "$ZIP")
cat > "$OUT/$ID.json" <<JSON
{ "id": "$ID", "sha256": "$SHA", "sizeBytes": $SIZE, $ROUTING_JSON "dataDate": "$DATA_DATE" }
JSON
echo "Built $ZIP ($SIZE bytes, sha256 $SHA)"
