# Microsoft GlobalMLBuildingFootprints overlay

Reproducible generator for a compact buildings overlay for Sao Mateus (ES,
Brazil) from Microsoft GlobalMLBuildingFootprints.

## Pinned source

- Dataset: Microsoft GlobalMLBuildingFootprints
- Index (2026-11-12):
  https://bfppub.blob.core.windows.net/$web/2026-11-12/dataset-links.csv
- Region: Brazil, pinned quadkeys
  `211022130`, `211022131`, `211022132`, `211022133`
  (see `build.ts` `QUADKEY_URLS` for exact part files)
- Licence: CDLA-Permissive-2.0
- Attribution: "© Microsoft and contributors (GlobalMLBuildingFootprints,
  CDLA-Permissive-2.0)". Keep OSM attribution for any OSM-derived layer.

## Default bbox (app pan bounds)

Default filter bbox is the app pan bounds:

`-40.25, -19.05, -39.55, -18.4` (minLon, minLat, maxLon, maxLat)

This is `APP_BOUNDS` / `TARGET_BBOX` in `filter_buildings.ts`. To widen the
extract (for example to the wider municipality bbox), pass `--bbox`:

```sh
deno run --allow-read --allow-write map/buildings/filter_buildings.ts \
  --input-dir /tmp/opencode/ms-buildings/brazil_quadkeys \
  --output /tmp/opencode/ms-buildings/buildings_wide.geojson \
  --bbox -40.46,-19.2,-39.5, -18.39
```

Or run `build.ts` with a custom bbox? `build.ts` uses `TARGET_BBOX` (app bounds)
by default; edit the call or filter separately for other bboxes.

## What the generator does

`build.ts` (reproducible end-to-end):

1. Downloads the four pinned Brazil quadkey `.csv.gz` files into a cache dir
   (skips files already present).
2. Filters features to the app bounds bbox.
3. Drops low-confidence footprints (`confidence < 0.7`) and tiny footprints
   (area `< 10 m2`).
4. Maps properties:
   - `height`: from source if numeric and not null; fallback `5` (metres)
   - `min_height`: `0`
   - `confidence` preserved when present
5. Rounds coordinates to 6 decimals.
6. Builds a gzip-compressed PMTiles archive via tippecanoe.
7. Runs `pmtiles verify`.

`filter_buildings.ts` exposes the pure filter helpers and the `filterToGeoJSON`
function used by `build.ts`.

Filters applied:

- Confidence: keep when `confidence >= 0.7` (missing confidence is kept).
- Area: keep when footprint area `>= 10 m2`.
- Bbox intersection with the target bbox.

## Commands

From `tools/`:

```sh
# Full reproducible build
TMPDIR=/home/io/.cache/buildings-out \
  deno run --allow-net --allow-read --allow-write --allow-run --allow-env \
  map/buildings/build.ts \
  --cache-dir /tmp/opencode/ms-buildings/brazil_quadkeys \
  --output /home/io/.cache/buildings-out/buildings.pmtiles \
  --geojson /home/io/.cache/buildings-out/buildings.geojson
```

Tippecanoe invocation (as performed by `build.ts`):

```sh
tippecanoe -o buildings.pmtiles -l buildings \
  -n "Pontual buildings" \
  -N "Microsoft GlobalMLBuildingFootprints, CDLA-Permissive-2.0" \
  -Z12 -z15 --drop-densest-as-needed \
  buildings_filtered.geojson
```

Tile compression is gzip (tippecanoe default); no `--no-tile-compression`.

Verify:

```sh
pmtiles verify buildings.pmtiles
```

## Measured result

- Archive: `/home/io/.cache/buildings-out/buildings.pmtiles`
- Size: 6549073 bytes (~6.5 MB)
- `pmtiles verify` passes.
- Two builds to different output paths produce identical byte sizes
  (6549073 bytes).

## Notes

- Do not commit extracted GeoJSON or PMTiles (large binaries). Keep them under
  `/tmp` or local scratch.
- Licence attribution must be included in any public map UI that displays these
  footprints.