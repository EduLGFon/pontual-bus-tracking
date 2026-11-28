import { assert, assertEquals, assertFalse } from "@std/assert";

type VendorAsset = {
  relativePath: string;
  bytes: number;
  sha256: string;
  upstreamUrl: string;
};

const vendorRoot = new URL("../../app/web/maps/vendor/", import.meta.url);
const noticeFile = new URL("NOTICE.md", vendorRoot);
const indexFile = new URL("../../app/web/index.html", import.meta.url);

const assets: VendorAsset[] = [
  {
    relativePath: "maplibre/maplibre-gl.mjs",
    bytes: 1120720,
    sha256: "3e7652abcc851c11130c2cf8420466a6406fa21005b7dead60c3cbd822daf5f9",
    upstreamUrl:
      "https://cdn.jsdelivr.net/npm/maplibre-gl@6.20.0/dist/maplibre-gl.mjs",
  },
  {
    relativePath: "maplibre/maplibre-gl-worker.mjs",
    bytes: 556631,
    sha256: "03106a5a6e0cff7d459d36f6ca0c3fdea15cfcacec85b5ad19370a49512de598",
    upstreamUrl:
      "https://cdn.jsdelivr.net/npm/maplibre-gl@6.20.0/dist/maplibre-gl-worker.mjs",
  },
  {
    relativePath: "maplibre/maplibre-gl.css",
    bytes: 71596,
    sha256: "a90798a1953017790e590f7e1bd35ff103a8a4263972cb47290b78adf86f8c20",
    upstreamUrl:
      "https://cdn.jsdelivr.net/npm/maplibre-gl@6.20.0/dist/maplibre-gl.css",
  },
  {
    relativePath: "pmtiles/pmtiles.js",
    bytes: 20229,
    sha256: "caf981bc46f6327ee7e65d5dc964d89d38a69f60edca2bd4c5c890c21b554c6c",
    upstreamUrl: "https://cdn.jsdelivr.net/npm/pmtiles@4.5.0/dist/pmtiles.js",
  },
];

// Hosts the PWA must never contact to load the map libraries.
const cdnHost = /jsdelivr|unpkg|cdn\./i;
// Remote URLs that would load code: HTML resource attributes and JS imports.
// Anchor hrefs and documentation links are not library loading URLs.
const remoteHtmlResource =
  /(?:src|href)\s*=\s*(?:["']\s*https?:\/\/|https?:\/\/)/i;
const remoteModuleImport = /(?:from\s*|import\s*\(\s*)["'`]https?:\/\//i;
const remoteLibraryFile =
  /https?:\/\/[^"'`\s)]*\/(?:maplibre-gl|pmtiles)(?:\.mjs|\.js|\.css)\b/i;

async function sha256(bytes: Uint8Array<ArrayBuffer>): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(
    new Uint8Array(digest),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
}

Deno.test("vendored map libraries match the pinned bytes and hashes", async () => {
  for (const asset of assets) {
    const bytes = await Deno.readFile(new URL(asset.relativePath, vendorRoot));
    assertEquals(bytes.length, asset.bytes, `${asset.relativePath} size`);
    assertEquals(
      await sha256(bytes),
      asset.sha256,
      `${asset.relativePath} sha256`,
    );
  }
});

Deno.test("MapLibre worker is resolvable next to the main module", async () => {
  const mainModule = await Deno.readTextFile(
    new URL("maplibre/maplibre-gl.mjs", vendorRoot),
  );
  assert(
    mainModule.includes("maplibre-gl-worker.mjs"),
    "main module references the web worker",
  );

  const worker = await Deno.stat(
    new URL("maplibre/maplibre-gl-worker.mjs", vendorRoot),
  );
  assert(worker.isFile, "worker sits next to the main module");
});

Deno.test("index.html loads the map libraries from local folders", async () => {
  const html = await Deno.readTextFile(indexFile);
  assert(html.includes("window.flutterMapLibre"), "flutterMapLibre options");
  assert(
    html.includes("maplibreGlBaseUrl: 'maps/vendor/maplibre/'"),
    "local maplibreGlBaseUrl",
  );
  assert(
    html.includes("pmtilesBaseUrl: 'maps/vendor/pmtiles/'"),
    "local pmtilesBaseUrl",
  );
  assert(html.includes("flutter_bootstrap.js"), "Flutter bootstrap is kept");
});

Deno.test("no runtime file fetches libraries from a CDN", async () => {
  const html = await Deno.readTextFile(indexFile);
  assertFalse(cdnHost.test(html), "CDN host in index.html");
  assertFalse(
    remoteHtmlResource.test(html),
    "remote script or stylesheet in index.html",
  );
  assertFalse(
    remoteModuleImport.test(html),
    "remote module import in index.html",
  );

  for (const asset of assets) {
    const source = await Deno.readTextFile(
      new URL(asset.relativePath, vendorRoot),
    );
    assertFalse(cdnHost.test(source), `CDN host in ${asset.relativePath}`);
    assertFalse(
      remoteModuleImport.test(source),
      `remote module import in ${asset.relativePath}`,
    );
    assertFalse(
      remoteLibraryFile.test(source),
      `remote library file URL in ${asset.relativePath}`,
    );
  }
});

Deno.test("NOTICE records the upstream URLs that are kept out of runtime files", async () => {
  const notice = await Deno.readTextFile(noticeFile);
  for (const asset of assets) {
    assert(
      notice.includes(asset.upstreamUrl),
      `${asset.upstreamUrl} in NOTICE`,
    );
    assert(
      notice.includes(asset.sha256),
      `${asset.relativePath} hash in NOTICE`,
    );
  }
  assert(notice.includes("BSD-3-Clause"), "licence in NOTICE");
  assert(
    notice.includes(
      "https://github.com/maplibre/maplibre-gl-js/blob/v6.20.0/LICENSE.txt",
    ),
    "maplibre-gl-js licence link",
  );
  assert(
    notice.includes("https://github.com/protomaps/PMTiles/blob/main/LICENSE"),
    "pmtiles licence link",
  );
});
