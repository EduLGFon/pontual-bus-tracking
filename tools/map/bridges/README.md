# OSM bridge decks

Reproducible generator for the `bridges.pmtiles` overlay used to render
viaduct/bridge decks in 3D (layer id `bridges`).

## Build

```sh
cd tools
deno run --allow-net --allow-read --allow-write --allow-run --allow-env \
  map/bridges/build.ts
```

Defaults cache XML and write outputs under `/tmp/opencode/osm-bridges`. Override
with `--cache-dir`, `--geojson`, `--output`. Tippecanoe and pmtiles binaries are
located via `TIPPECANOE_BIN` / `PMTILES_BIN` env vars.

## Data

Small pinned OSM cells are fetched from the OSM API `/api/0.6/map?bbox=`
(Overpass is currently unavailable) with a `User-Agent`. Cached XML stays under
`/tmp` and is never committed. Bridge ways are buffered into deck polygons:
width from `lanes*3.5+2` or the `width` tag (default 9 m, clamped 4..20 m);
height from `height` (m), else `layer*4+4`, else 6 m (clamped 3..20 m);
`min_height = height - 1.2` (thin floating deck).

## Output

- GeoJSON FeatureCollection with `height` and `min_height` properties.
- PMTiles `bridges.pmtiles`, layer id `bridges`, tippecanoe zoom 13-16.
- Target size < 1 MB (measured ~5 KB for the pinned cells).

## Attribution

Data (c) OpenStreetMap contributors, ODbL. OSM attribution is already shown by
the map UI.
