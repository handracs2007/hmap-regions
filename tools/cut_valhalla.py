#!/usr/bin/env python3
"""Copies the Valhalla tiles that touch a region: cut_valhalla.py <tile-dir> <west,south,east,north> <out-dir>."""
import shutil
import sys
from pathlib import Path

SIZE = {0: 4.0, 1: 1.0, 2: 0.25}  # degrees per tile at each hierarchy level


def bounds(relative: Path):
    """(west, south, east, north) of a tile such as 2/000/791/318.gph."""
    parts = relative.with_suffix("").parts
    size = SIZE[int(parts[0])]
    row, col = divmod(int("".join(parts[1:])), int(360 / size))
    west, south = -180 + col * size, -90 + row * size
    return west, south, west + size, south + size


def main(tiles: str, bbox: str, out: str):
    w, s, e, n = map(float, bbox.split(","))
    copied = 0
    for tile in sorted(Path(tiles).rglob("*.gph")):
        relative = tile.relative_to(tiles)
        tw, ts, te, tn = bounds(relative)
        if tw < e and te > w and ts < n and tn > s:
            target = Path(out) / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(tile, target)
            copied += 1
    if not copied:
        sys.exit("No routing tiles for this region")
    print(f"Copied {copied} routing tiles")


if __name__ == "__main__":
    main(*sys.argv[1:])
