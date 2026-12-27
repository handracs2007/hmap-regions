# hmap-regions

Public offline map packs for the HMap Android app. Each pack holds vector map tiles, a routing graph and a
search index for one region, built from [OpenStreetMap](https://www.openstreetmap.org/copyright) data
(© OpenStreetMap contributors, ODbL) via [Geofabrik](https://download.geofabrik.de/) extracts.

This repo contains **only map data and the scripts that build it**: no app code, keys or personal data.

- `catalogue.json` is the list the app fetches. Each entry has the pack's download URL, size and SHA-256;
  the app verifies the checksum before installing.
- `regions/<id>.json` defines a region (name, bounding box, Geofabrik source extract). Add a file to offer a new region.
- `.github/workflows/build.yml` rebuilds every region on the 1st of each month (or on demand: Actions → Build regions → Run workflow)
  and updates `catalogue.json`.
- `tools/` is the pack builder (Planetiler for tiles, GraphHopper 7.0 for routing, a small script for search).
  Keep GraphHopper's version and profile in sync with the app.

## Cross-state routing

Each pack also carries Valhalla routing tiles (`valhalla/`). The build job makes them once per source
extract and cuts them per region, so regions that share a `routingBuild` can be joined on the phone.
Regions from one source are therefore always rebuilt together. Never mix tiles from different builds:
the result can be a wrong route with no error.
