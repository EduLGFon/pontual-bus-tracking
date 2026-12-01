# Offline city map (São Mateus)

Self-contained vector basemap of the municipality as own `.pmtiles` file with light/dark styles. Zero runtime requests to third-party tile/font/sprite hosts.

## 1. Usage today
2D is the default on the line screen: `LineMap` (`app/lib/ui/features/line/line_map.dart`) renders full-bleed `flutter_map` under line bottom sheet: vehicle markers (capped 20, summarised beyond), viewer dot (drawn only, never sent), optional route polyline, camera controls, always-visible OSM attribution chip. Tiles from `osmTileLayer` (`app/lib/features/map/tile_source.dart`): app User-Agent, 50 MB cache cap, pan bounds over São Mateus, zoom 12-17. URL template via remote flags with OSM fallback. Offline pipeline/styles/config sit behind same seam (D40). A 48 dp `2D`/`3D` switch opts into the MapLibre view; only one engine is mounted at a time (D147).

### 1.1 Renderer, dual mode and shipped assets

- **Dual mode (D147):** 2D `flutter_map` is the default; 3D is opt-in, persisted as `map_mode_v1`, with web deferred import. Both engines share vehicles, stops, route, viewer, personal stop, selected key and theme. Switching disposes the previous engine and pauses 3D while hidden.
- **Renderer (D148):** `maplibre` 0.4.0 exact pin, FFI native plus JS interop web. Both platforms read our own 41.6 MB Protomaps `sao_mateus.pmtiles` by HTTP range requests from `pontual.spotnik.space`. The measured arm64 AAB download is 14,285,753 B of the hard 15,728,640 B gate, about +5.2 MB over the raster-only baseline. No terrain, satellite, Google 3D tiles, Mapbox or MapTiler.
- **Styles and extrusion (D149):** `app/assets/map/protomaps-light.json` and `protomaps-dark.json` (MapLibre v8, Protomaps v4 schema) add POIs, street labels and landuse detail. `buildings-3d` is a `fill-extrusion` layer at minzoom 15 using `coalesce(get height, 5)`, so missing OSM heights fall back to 5 m; the flat `buildings` fill stays.
- **Tilt and data saver:** max pitch 45 degrees, no rotation, no compass; the tilt control appears at zoom 15+ using pt-BR labels "Inclinar mapa" / "Voltar ao topo". Reduced motion jumps instead of animating. Data saver caps zoom at 16, forces pitch 0 and hides the tilt control.
- **Glyphs (D151):** Noto Sans Regular 0-255, 76,044 B PBF, OFL, at `app/web/maps/fonts/Noto Sans Regular/0-255.pbf` with `NOTICE.md`; sha256 `62c6d49b15fa836eb6aa45e259c7ca6762f44b011b09e47776efbe4a6db1b397`. Web resolves `maps/fonts/{fontstack}/{range}.pbf` relative to the app origin; native uses our own host. No font CDN.
- **Vendored web files (D150):** all served from our own origin under `app/web/maps/vendor/`, with hashes verified against `app/web/maps/vendor/NOTICE.md`:

  | File | Version | Bytes | sha256 |
  | --- | --- | ---: | --- |
  | `maplibre/maplibre-gl.mjs` | 6.20.0 | 1120720 | `3e7652abcc851c11130c2cf8420466a6406fa21005b7dead60c3cbd822daf5f9` |
  | `maplibre/maplibre-gl-worker.mjs` | 6.20.0 | 556631 | `03106a5a6e0cff7d459d36f6ca0c3fdea15cfcacec85b5ad19370a49512de598` |
  | `maplibre/maplibre-gl.css` | 6.20.0 | 71596 | `a90798a1953017790e590f7e1bd35ff103a8a4263972cb47290b78adf86f8c20` |
  | `pmtiles/pmtiles.js` | 4.5.0 | 20229 | `caf981bc46f6327ee7e65d5dc964d89d38a69f60edca2bd4c5c890c21b554c6c` |

  `window.flutterMapLibre` sets local base URLs before bootstrap; the worker stays beside the main module. Both libraries are BSD-3-Clause.
- **Offline pack (D154, D159):** native-only, downloaded from our own host into app support `maps/sao_mateus.pmtiles`. The archive is rebuilt from the newest Protomaps build on every static deploy, so the exact size moves; the settings row shows the served total once known and a ~41,6 MB estimate before that. Streaming writes to `.part` with the archive validator (strong ETag, else Last-Modified) in a `.part.meta` sidecar, resumes with `Range` plus `If-Range` on HTTP 206 (HTTP 200 or a validator change restarts from zero), and promotes only when the bytes match the served `Content-Length`/`Content-Range` total plus `PMTiles` magic. Delete removes `.part`, its sidecar and the archive and falls back to range reads. Web hides the setting and keeps range reads; a native download applies on the next 3D mount.
- **Buildings overlay (D157):** optional `buildings.pmtiles`, 22,772,988 B with 161,592 Microsoft GlobalMLBuildingFootprints footprints under CDLA-Permissive-2.0. Both styles define a `buildings` vector source with token `pmtiles://{BUILDINGS_URL}` (default `https://pontual.spotnik.space/maps/buildings.pmtiles`, overridable with `MAP3D_BUILDINGS_URL`), and `buildings-3d` reads it with the same 5 m height fallback. The flat OSM `buildings` fill stays. The 3D view adds "Edificios: (c) Microsoft e contribuidores (CDLA-Permissive-2.0)" when the overlay is active. **Hosting prerequisite:** upload the file to the static host before release; a missing overlay must not break the base map or OSM extrusion.
- **QA evidence:** headed Chrome 158.0.8127.88 on the m29 physical X display, 1280x881, camera zoom 16 / pitch 45 / bearing 0. CDP confirmed `buildings-3d` (minzoom 15) and hardware WebGL; Pillow analysis found 4.29 % sidewall candidates in the central crop; the worker returned 200 with 556,631 B and 7 of 19 PMTiles range requests completed with 206. Artifacts `qa-3d-tilt/report.md` and `tilt.png` (MD5 `2a13a7c3cc86b61282d37ae902073c25`) stay outside the repo. The glyph range 404s logged in that run predate D156's local glyph path fix.

## 2. License (GPLv2-only reading)
`LICENSE` is GPLv2 with no per-file "or later" notices -> treated GPLv2-only. Apache-2.0 and GPLv3-only NOT compatible.

| Item | License | Compatible | Notes |
|---|---|---|---|
| flutter_map 8.3.2 | BSD-3 | Yes | 2D default, already used |
| maplibre 0.4.0 | BSD-3 (upstream MapLibre) | Yes | shipped exact pin, FFI native + JS web (D148) |
| maplibre-gl 6.20.0 + pmtiles 4.5.0 JS (vendored web) | BSD-3 | Yes | own origin, hashes in `app/web/maps/vendor/NOTICE.md` (D150) |
| vector_map_tiles* (rejected) | BSD-3/MIT | Yes, stale | pins flutter_map ^7, conflicts ^8.3.2; unmaintained since 2024 |
| pmtiles CLI 1.31.2 (build tool only) | BSD-3 | Yes | never shipped |
| Microsoft GlobalMLBuildingFootprints overlay | CDLA-Permissive-2.0 | data | attribution line required; optional, see 1.1 (D157) |
| Protomaps basemap code/schema | BSD-3/MIT (Tilezen) | Yes | style design CC0, icons MIT |
| Tile data (OSM + Natural Earth) | ODbL | N/A (data) | Derivative Database |
| Our styles (app/assets/map/*.json) | CC0 | Yes | written from scratch |
| Noto Sans (glyphs) | SIL OFL 1.1 | Yes | separate font asset |
| latlong2 (transitive via flutter_map) | Apache-2.0 | No (pre-existing) | FSF: Apache-2.0 compatible only with GPLv3. Predates; flagged INFRA-19 |
| flutter_map_tile_caching | - | - | not used |

ODbL obligations: `.pmtiles` extract is Derivative Database; distribute under ODbL, keep file public alongside release, keep "© OpenStreetMap contributors" attribution visible (existing chip, kept offline), link OSM copyright. Rendered images are Produced Work needing only attribution. `.pmtiles` not GPL code. `flutter_map_tile_caching` unnecessary.

## 3. Build (reproducible)
Prereq: pmtiles CLI 1.31.2 on PATH or via `PMTILES_BIN`.

```
curl -sSfLO https://github.com/protomaps/go-pmtiles/releases/download/v1.31.2/go-pmtiles_1.31.2_Linux_x86_64.tar.gz
tar xzf go-pmtiles_1.31.2_Linux_x86_64.tar.gz pmtiles
sudo install pmtiles /usr/local/bin/pmtiles
pmtiles version  # must print 1.31.2
```

Pick asset by machine (Linux x86_64/arm64, macOS arm64/x86_64, Windows x86_64). `exec format error` = wrong asset. Without binary, tasks fail with install help (exit 1). `map-extract` and `map-verify` run binary via `PMTILES_BIN`/PATH (broad `--allow-run` + full `--allow-read`); `map-bbox`/`map-test` stay scoped, spawn nothing. Extract reads byte ranges from Protomaps daily planet build (data file, not tile endpoint) - no bulk tile download.

```
# from tools/
deno task map-bbox     # coverage check: municipality + app bounds + routes
deno task map-extract  # builds sao_mateus.pmtiles (~21s, ~46MB transfer)
deno task map-verify   # pmtiles verify + header + size report
```

Build inputs in `tools/map/bbox.json`: `protomaps_build` defaults to `latest`, so `map-extract` follows the newest published Protomaps daily build; set `PROTOMAPS_BUILD=YYYYMMDD` (or a concrete `protomaps_build`) to pin one. Extract bbox `-40.46,-19.20,-39.50,-18.39` (municipality relation 1834958 + buffer, extended east for app pan bounds over Guriri waters); bbox changes only if municipality boundary or app bounds change.

Glyphs (one-time, then committed): generate PBF glyphs from Noto Sans Regular (OFL) for `fonts/{fontstack}/{range}.pbf` path styles reference. VERIFY exact `font-maker` invocation at build time; output next to tiles on static host (`maps/fonts/`), never third-party host.

## 4. Update routine (OSM data changes)
1. Nothing to pin by default: `map-extract` resolves the newest published build on its own.
2. To pin a build (reproducible or emergency), set `PROTOMAPS_BUILD=YYYYMMDD` or a concrete `protomaps_build` in `tools/map/bbox.json`.
3. Run three commands; confirm `map-bbox` passes (fails when any committed route trace leaves bbox); note size.
4. Deploy file to static host (section 5); record build date + size in `DECISIONS.md`.

## 5. Hosting and runtime
- File: `sao_mateus.pmtiles`, ~41-44 MB at z0-15 depending on the daily build (41.6 MB from `20261201`). CI builds from the newest published Protomaps build on every static deploy (`deploy-static.yml`: installs pmtiles 1.31.2, runs `map-bbox`, `map-extract`, `map-verify`) and publishes at `maps/sao_mateus.pmtiles`. Never commit file (`*.pmtiles` gitignored); local `deno task map-extract` for verification/size only. Old upstream builds are deleted after a few days, so a pinned date 404s; the pipeline follows newest-published instead, with `PROTOMAPS_BUILD` as the pin override.
- Web: serve from Pages host at `maps/sao_mateus.pmtiles`, read via HTTP range requests so browser fetches only needed chunks. Verify ranges after deploy: `curl -s -r 0-100 -o /dev/null -w "%{http_code}" https://<static>/maps/sao_mateus.pmtiles` must print `206`. Without range support the 3D view cannot read the basemap and falls back to the 2D map; check ranges on every static deploy.
- Android: 2D keeps the capped OSM raster cache and works offline from those cached tiles. For 3D, the 41.6 MB file is NOT bundled in the AAB (breaks the 15 MB budget); the renderer reads byte ranges from our own host, and the optional native-only offline pack (section 1.1, size follows the daily build) can be downloaded into app storage for full offline 3D. A missing/corrupt pack falls back to range reads, and a failed 3D load falls back to 2D with the same attribution.
- Styles: `app/assets/map/protomaps-light.json` / `protomaps-dark.json` (MapLibre v8, Protomaps v4 schema only). No sprites; glyphs resolve relative to the app origin on web and our own host on native. Labels use `coalesce(name:pt, name)`; probed z14 centro tile contains `name:pt`, Guriri tile has `name` only, so the fallback matters.
- Config seam: `app/lib/features/map/offline_map.dart` (`mapStyleAssetFor`, `resolvePmtilesUrl`, `substitutePmtilesUrl`, `styleHasNoThirdPartyHosts`, last enforced by test) plus `app/lib/features/map3d/map3d_style.dart` for glyph resolution and the optional local file URL.
- Renderer: shipped `maplibre` 0.4.0 exact pin (D148), FFI native plus JS interop web; vendored web libraries and glyphs come from our own origin (D150, D151). Merged-manifest audit and the arm64 size gate are enforced in CI; owner device fps/PSS/battery pass remains a release gate (D152).
- Buildings overlay: upload `buildings.pmtiles` (22,772,988 B, 161,592 footprints, CDLA-Permissive-2.0) to `maps/buildings.pmtiles` on the static host before release (D157). The base map and OSM extrusion work without it; no third-party host is used.

## 6. Measurements
| Item | Value |
|---|---|
| PMTiles z0-15 (shipped) | 41.6 MB (46 MB transferred, overfetch 0.05, 77 requests, ~21s) |
| z0-14 / z0-13 / z0-12 variants | 28.1 / 17.8 / 10.6 MB (2026-10-12 build; not re-measured) |
| Tile probe centro z14 (36.6 KB decoded) | roads, places, name, name:pt present |
| Tile probe Guriri z14 (2.1 KB decoded) | roads + name present, covered |
| Municipality + app bounds + routes coverage | pass (deno task map-bbox) |
| 2D style assets delta | ~10 KB (styles + config only; tiles not bundled) |
| arm64 AAB download (3D shipped) | 14,285,753 B of 15,728,640 B hard gate; about +5.2 MB renderer cost over the raster-only baseline |
| Web transfer first map view | styles ~2x5 KB + PMTiles byte ranges; 3D engine and vendor files load on demand |
| Vendored web libraries | maplibre-gl mjs 1,120,720 B, worker 556,631 B, css 71,596 B; pmtiles.js 20,229 B (hashes in 1.1) |
| Glyphs (web, own origin) | Noto Sans Regular 0-255, 76,044 B, OFL |
| Optional offline pack (native only) | size follows the daily build (~41.6 MB); served total plus `PMTiles` magic required, `If-Range` resume on 206 |
| Buildings overlay (optional) | 161,592 footprints, 22,772,988 B, CDLA-Permissive-2.0; static upload prerequisite |
| Device fps / PSS / battery on a rider phone | pending owner device pass; only lab m29 headed tilt QA recorded (1.1) |
| flutter analyze / tests | clean; 6 new client tests, 2 new tool tests pass |

Zoom choice: keep tiles at z0-15 (matches planet build, no rebuild) and overzoom vector data to app maxZoom 17. Geometry stays sharp; detail density stops increasing past 15 - correct for bus tracking (street names and stop context present at 14-15).

## 7. Raster fallback (evaluated, not chosen)
Pre-rendered raster light+dark sets for same bbox at z12-16 would be ~37k tiles/theme (~28k at z16 alone), hundreds of MB/theme at typical PNG sizes, times two for both themes, vs one 41.6 MB vector file serving both. Raster also needs tile server or bulk prefetch (against OSM policy when self-rendered infra absent), while vector range reads stay lazy. Verdict: vector wins by order of magnitude on size and offline simplicity. The vector renderer is now shipped, so this stays a fallback option only; no raster set is bundled. Record fps/PSS/battery in the owner low-end device pass before release (D152).

## 8. Privacy and failure behavior
- Zero runtime requests to third-party tile/font/sprite hosts: enforced by `offline_map_test.dart` (`styleHasNoThirdPartyHosts` over real style files) plus pre-release network-inspection checklist (airplane-mode Android, clean-cache web with request log).
- Tested: 2D cached tiles or raster fallback, theme switching swaps the style asset, and a corrupt/missing offline pack never reaches the renderer. Widget tests cover the offline settings states; a missing overlay leaves the base map and OSM extrusion intact (D154, D157).
- Attribution stays visible in every mode: "© OpenStreetMap contributors" chip linking to OSM copyright page; with the Microsoft overlay active the 3D view also shows "Edificios: (c) Microsoft e contribuidores (CDLA-Permissive-2.0)".
- No coordinates are sent by the map or the offline pack download. The pack uses our static host and app storage only, with no new permission or background work (D154).

Project refs: ARCHITECTURE.md 3.3, 8.9, 8.12, 10.1, 12; DECISIONS.md D40, D75, D147-D158; INFRA-19.