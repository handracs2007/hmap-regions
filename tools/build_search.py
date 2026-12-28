#!/usr/bin/env python3
"""Builds search.db (POIs, places, streets) for a region pack from an OSM extract.

Usage: build_search.py region.osm.pbf search.db
Needs osmium-tool on PATH. The schema is read by app/.../places/PoiSearch.kt.
"""
import json
import os
import re
import sqlite3
import subprocess
import sys
import tempfile
import unicodedata

POI_KEYS = ("amenity", "shop", "tourism", "leisure", "historic", "office", "healthcare", "craft")
# Listed even without a name, under this one: drivers look for them, and most have none in OSM.
UNNAMED = {"fuel": "Petrol station", "toilets": "Toilets"}
SKIP_AMENITY = {"bench", "waste_basket", "parking_space", "bicycle_parking", "shelter", "vending_machine",
                "recycling", "post_box", "drinking_water", "waste_disposal", "street_lamp", "grave_yard"}
STREET_HIGHWAYS = {"motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential",
                   "living_street", "service", "road"}


def norm(s: str) -> str:
    s = unicodedata.normalize("NFKD", s)
    s = "".join(c for c in s if not unicodedata.combining(c)).lower()
    return re.sub(r"\s+", " ", s).strip()


def first_point(geom):
    t, c = geom["type"], geom["coordinates"]
    while isinstance(c[0], list):
        # descend to a middle vertex for lines, first for polygons
        c = c[len(c) // 2] if t in ("LineString", "MultiLineString") else c[0]
        t = "x"
    return c  # lon, lat


def category(tags):
    for k in POI_KEYS:
        if k in tags:
            if k == "amenity" and tags[k] in SKIP_AMENITY:
                return None
            return f"{k}:{tags[k]}"
    if "place" in tags:
        return f"place:{tags['place']}"
    if "highway" in tags and tags["highway"] in STREET_HIGHWAYS:
        return "street"
    return None


def display_name(tags):
    """The name to list a feature under, or None to leave it out."""
    if tags.get("amenity") == "toilets" and tags.get("access") in ("private", "no"):
        return None
    return tags.get("name") or UNNAMED.get(tags.get("amenity"))


def address(tags):
    parts = []
    street = tags.get("addr:street")
    if street:
        parts.append((tags.get("addr:housenumber", "") + " " + street).strip())
    for k in ("addr:suburb", "addr:city", "addr:town", "addr:village"):
        if tags.get(k):
            parts.append(tags[k])
            break
    return ", ".join(parts)


def main(pbf, out):
    with tempfile.TemporaryDirectory() as tmp:
        named = os.path.join(tmp, "named.osm.pbf")
        geo = os.path.join(tmp, "named.geojsonseq")
        wanted = ["nwr/name", "nwr/amenity=" + ",".join(UNNAMED)]
        subprocess.run(["osmium", "tags-filter", "--overwrite", "-o", named, pbf, *wanted], check=True)
        subprocess.run(["osmium", "export", "--overwrite", "-f", "geojsonseq", "-o", geo, named], check=True)
        with open(geo, encoding="utf-8") as fh:
            data = fh.read()
    db = sqlite3.connect(out)
    db.executescript("""
        DROP TABLE IF EXISTS poi;
        CREATE TABLE poi(id INTEGER PRIMARY KEY, name TEXT NOT NULL, name_norm TEXT NOT NULL,
                         category TEXT NOT NULL, address TEXT NOT NULL, lat REAL NOT NULL, lon REAL NOT NULL);
        CREATE INDEX poi_name ON poi(name_norm);
    """)
    seen_streets = set()
    n = 0
    for line in data.split("\x1e"):
        line = line.strip()
        if not line:
            continue
        f = json.loads(line)
        tags = f.get("properties", {})
        name = display_name(tags)
        cat = category(tags)
        if not name or not cat or not f.get("geometry"):
            continue
        lon, lat = first_point(f["geometry"])
        if cat == "street":
            key = norm(name)
            if key in seen_streets:
                continue
            seen_streets.add(key)
        db.execute("INSERT INTO poi(name,name_norm,category,address,lat,lon) VALUES (?,?,?,?,?,?)",
                   (name, norm(name), cat, address(tags), lat, lon))
        n += 1
    db.commit()
    db.execute("VACUUM")
    db.close()
    print(f"search.db: {n} entries")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
