# Self-hosted map spike (U7)

Spike only. No production renderer, dependency, or binary asset added. See
`docs/maps.md` for the shipped pipeline and `ARCHITECTURE.md` 3.3/8.12/10.1.

## Options evaluated

| Option                                       | Size                                                          | License                                                                   | Update cadence                                            | Offline                                                                       | Web vs Android                                                | Privacy                                                                       | Fit with seams                                                                        |
| -------------------------------------------- | ------------------------------------------------------------- | ------------------------------------------------------------------------- | --------------------------------------------------------- | ----------------------------------------------------------------------------- | ------------------------------------------------------------- | ----------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| (a) Self-hosted Protomaps PMTiles + MapLibre | 41.6 MB city extract at z0-15 (one file, both themes)         | ODbL data, BSD-3 code/schema, CC0 style design, MIT icons, SIL OFL glyphs | Bump Protomaps build date in `bbox.json`, rerun map tasks | Android: fetch once to app storage, then fully offline; web: HTTP range reads | Web uses range requests; Android needs file path              | No third-party tile/font/sprite host; enforced by `styleHasNoThirdPartyHosts` | Matches `offline_map.dart` config and `TileSource` seam; renderer still pending (D40) |
| (b) Self-hosted raster tiles                 | Hundreds of MB per theme (37k tiles/theme, ~28k at z16 alone) | ODbL data, render infra license TBD                                       | Re-render full set on every data refresh                  | Requires tile server or bulk prefetch (against OSM policy without own infra)  | Web needs tile server; Android needs large bundle or prefetch | Self-hosted possible but heavy                                                | Could replace `osmTileLayer` URL only, but size and ops dominate                      |
| (c) Bundled low-zoom fallback                | ~10.6 MB at z0-12 (older measurement)                         | Same as (a)                                                               | Same as (a) but capped zoom                               | Could bundle in APK? still over 15 MB RNF14 budget if combined with app       | Web can use low-res overview                                  | Self-hosted                                                                   | Fits seam but loses street detail; acceptable only as failure fallback                |

## Validation

`tools/map/own_map_spike.ts` validates a PMTiles v3 header from a local fixture
or a remote URL (single `Range: bytes=0-126` request) and prints a size/zoom
budget. Header check: 127-byte header, magic `PMTiles`, version 3. Budget check:
file size <= 50 MB shipped cap, stored zoom between 12 and 15.

Tests in `tools/map/own_map_spike_test.ts` use only synthetic fixtures and never
download the 41 MB extract or any network resource.

## Recommendation

Choose (a): self-hosted Protomaps PMTiles + MapLibre, keeping the existing OSM
raster path as fallback until the renderer lands.

Next steps:

1. Approve `maplibre_gl` dependency via ADR with APK size delta, merged manifest
   audit, and low-end render test (D40).
2. Wire renderer behind `offline_map.dart` seam; add widget tests for missing,
   corrupt, and theme-switch cases.
3. Verify HTTP range support on the static host (`206` for byte ranges).
4. Record measured render metrics (time to first render, PSS, fps) on a low-end
   device before promoting beyond spike.

Risks:

- Dependency not yet approved; renderer integration unmeasured on low-end
  phones.
- 41.6 MB one-time download on Android; needs progress UI and retry.
- ODbL attribution and public file hosting obligations must stay intact.
- Upstream Protomaps deletes old daily builds after a few days; `map-extract`
  follows the newest published build and only pins when `PROTOMAPS_BUILD` or
  `protomaps_build` is set.
