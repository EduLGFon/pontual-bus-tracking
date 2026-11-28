# Microsoft GlobalMLBuildingFootprints overlay (spike)

Reproducible steps to measure a buildings overlay for Sao Mateus (ES, Brazil)
from Microsoft GlobalMLBuildingFootprints.

## Pinned source

- Dataset: Microsoft GlobalMLBuildingFootprints
- Index (2026-11-12):
  https://bfppub.blob.core.windows.net/$web/2026-11-12/dataset-links.csv
- Region: Brazil (quadkeys intersecting the city bbox, see below)
- Licence: CDLA-Permissive-2.0 (see upstream LICENSE/terms)
- Attribution: "© Microsoft and contributors (GlobalMLBuildingFootprints,
  CDLA-Permissive-2.0)". When combined with OSM-derived basemap data, keep OSM
  attribution as required by ODbL for that layer.

## Target bbox (from project docs)

- `-40.46, -19.20, -39.50, -18.39` (minLon, minLat, maxLon, maxLat)

## What this spike does

1. Downloads the Brazil quadkey GeoJSONL tiles (`.csv.gz`, geojsonl content)
   that intersect the bbox.
2. Filters features to the bbox and maps properties:
   - `height`: from source if numeric and not null; fallback `5` (metres)
   - `min_height`: `0`
   - `confidence` preserved when present
3. Produces a filtered GeoJSON FeatureCollection, then converts to PMTiles via
   tippecanoe.

## Commands (from repo root or tools/)

From `tools/`:

```sh
# 1) Download the 4 intersecting Brazil quadkey files (example URLs from dataset-links.csv 2026-11-12)
mkdir -p /tmp/opencode/ms-buildings/brazil_quadkeys
# (see Measured run below for exact URLs used)

# 2) Filter to bbox -> GeoJSON
deno run --allow-read --allow-write map/buildings/filter_buildings.ts \
  --input-dir /tmp/opencode/ms-buildings/brazil_quadkeys \
  --output /tmp/opencode/ms-buildings/buildings_sao_mateus.geojson
```

Build PMTiles (after building tippecanoe from source or installing it):

```sh
/tmp/tippecanoe/tippecanoe -o /tmp/opencode/ms-buildings/buildings.pmtiles \
  -l buildings -Z12 -z15 --drop-densest-as-needed --no-tile-compression \
  /tmp/opencode/ms-buildings/buildings_sao_mateus.geojson
```

Verify:

```sh
pmtiles verify /tmp/opencode/ms-buildings/buildings.pmtiles
```

## Measured run (2026-11-28, this worktree)

- Quadkey tiles downloaded (all gzip geojsonl, Brazil region):
  - `211022130` (part-00180..., 5.4 MB compressed) —
    https://bfppub.z5.web.core.windows.net/2026-11-12/global-buildings.geojsonl/RegionName=Brazil/quadkey=211022130/part-00180-4b4e6876-7466-49a9-940f-834dab87ccde.c000.csv.gz
  - `211022131` (part-00127..., 3.9 MB compressed) —
    https://bfppub.z5.web.core.windows.net/2026-11-12/global-buildings.geojsonl/RegionName=Brazil/quadkey=211022131/part-00127-4b4e6876-7466-49a9-940f-834dab87ccde.c000.csv.gz
  - `211022132` (part-00065..., 9.9 MB compressed) —
    https://bfppub.z5.web.core.windows.net/2026-11-12/global-buildings.geojsonl/RegionName=Brazil/quadkey=211022132/part-00065-4b4e6876-7466-49a9-940f-834dab87ccde.c000.csv.gz
  - `211022133` (part-00004..., 5.4 MB compressed) —
    https://bfppub.z5.web.core.windows.net/2026-11-12/global-buildings.geojsonl/RegionName=Brazil/quadkey=211022133/part-00004-4b4e6876-7466-49a9-940f-834dab87ccde.c000.csv.gz
- Total downloaded (compressed): ~24.6 MB
- Filtered GeoJSON: `/tmp/opencode/ms-buildings/buildings_sao_mateus.geojson`
  (56 MB, 161592 features). Heights fallback applied (`height=5`,
  `min_height=0`) for null/missing heights.
- tippecanoe: built from source (felt/tippecanoe, clone --depth 1) in
  `/tmp/tippecanoe`; command:
  `/tmp/tippecanoe/tippecanoe -o /tmp/opencode/ms-buildings/buildings.pmtiles -l buildings -Z12 -z15 --drop-densest-as-needed --no-tile-compression /tmp/opencode/ms-buildings/buildings_sao_mateus.geojson`
- PMTiles output: `/tmp/opencode/ms-buildings/buildings.pmtiles`, 21.72 MB
  (22772988 bytes). `pmtiles verify` passed.
- Build time (filter + tippecanoe): filter under ~30s; tippecanoe run completed
  (progress to 100%) on this machine.

## Evaluation (recommendation)

- **Coverage**: ~161.6k building footprints in the bbox is a large increase vs
  OSM-only (~560 ways in a ~2.5 km radius noted in context). Worth adopting for
  visual density in 3D tilt views.
- **Heights**: No reliable heights in this source; fallback 5 m is coarse. A
  later pass could join OSM heights/tags or evaluate other sources (e.g. Google
  Open Buildings 2.5D, different licence) if needed.
- **Size/cost**: 21.72 MB (22772988 bytes) PMTiles for the full bbox is
  reasonable for static hosting with range requests; should be tested for render
  performance on target devices.
- **Next step to ship**: add a `buildings` source+layer to the MapLibre style
  (separate layer), host `buildings.pmtiles` on the static host, load only in 3D
  view with care for performance; add attribution in UI.

## Notes

- Do not commit extracted GeoJSON or PMTiles (large binaries). Keep them under
  `/tmp` or local scratch.
- Licence attribution must be included in any public map UI that displays these
  footprints.
