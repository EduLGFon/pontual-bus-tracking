# Vendored web map libraries

The PWA loads these files from its own origin. No third-party host is contacted
at runtime. `web/index.html` points `window.flutterMapLibre` at the local
folders, which takes precedence over the `maplibre_web` CDN defaults.

Fetched on 2026-11-28 from the pinned upstream URLs below. Sizes are in bytes
and hashes are SHA-256 of the exact files committed here.

| Package | Version | Upstream URL | Runtime path | Bytes | sha256 |
| --- | --- | --- | --- | ---: | --- |
| maplibre-gl | 6.20.0 | https://cdn.jsdelivr.net/npm/maplibre-gl@6.20.0/dist/maplibre-gl.mjs | `maps/vendor/maplibre/maplibre-gl.mjs` | 1120720 | `3e7652abcc851c11130c2cf8420466a6406fa21005b7dead60c3cbd822daf5f9` |
| maplibre-gl | 6.20.0 | https://cdn.jsdelivr.net/npm/maplibre-gl@6.20.0/dist/maplibre-gl-worker.mjs | `maps/vendor/maplibre/maplibre-gl-worker.mjs` | 556631 | `03106a5a6e0cff7d459d36f6ca0c3fdea15cfcacec85b5ad19370a49512de598` |
| maplibre-gl | 6.20.0 | https://cdn.jsdelivr.net/npm/maplibre-gl@6.20.0/dist/maplibre-gl.css | `maps/vendor/maplibre/maplibre-gl.css` | 71596 | `a90798a1953017790e590f7e1bd35ff103a8a4263972cb47290b78adf86f8c20` |
| pmtiles | 4.5.0 | https://cdn.jsdelivr.net/npm/pmtiles@4.5.0/dist/pmtiles.js | `maps/vendor/pmtiles/pmtiles.js` | 20229 | `caf981bc46f6327ee7e65d5dc964d89d38a69f60edca2bd4c5c890c21b554c6c` |

## Licences

- maplibre-gl-js 6.20.0: BSD-3-Clause. Project:
  https://github.com/maplibre/maplibre-gl-js . Upstream licence:
  https://github.com/maplibre/maplibre-gl-js/blob/v6.20.0/LICENSE.txt .
- pmtiles 4.5.0 (JavaScript reference implementation): BSD-3-Clause. Project:
  https://github.com/protomaps/PMTiles . Upstream licence:
  https://github.com/protomaps/PMTiles/blob/main/LICENSE .

## Runtime wiring

`app/web/index.html` sets, before the Flutter bootstrap:

```js
window.flutterMapLibre = {
  maplibreGlBaseUrl: 'maps/vendor/maplibre/',
  pmtilesBaseUrl: 'maps/vendor/pmtiles/',
};
```

The paths are relative and resolve against `<base href>`, so a non-root deploy
works without changes. `maplibre_web` appends `maplibre-gl.mjs`,
`maplibre-gl.css` and `pmtiles.js` to these folders. The main module resolves
`maplibre-gl-worker.mjs` relative to its own URL, so the worker must stay next
to it.
