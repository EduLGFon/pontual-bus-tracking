#!/usr/bin/env -S deno run --allow-net --allow-read --allow-write --allow-run --allow-env
/**
 * Reproducible build for the Microsoft satellite-derived buildings overlay.
 *
 * Downloads the pinned 2026-11-12 Brazil quadkeys (if missing), filters to the
 * app bounds, drops low-confidence and tiny footprints, and builds a gzip-
 * compressed PMTiles archive via tippecanoe. Prints the measured archive size.
 */

import { filterToGeoJSON, TARGET_BBOX } from "./filter_buildings.ts";

const QUADKEY_URLS = [
  "https://bfppub.z5.web.core.windows.net/2026-11-12/global-buildings.geojsonl/RegionName=Brazil/quadkey=211022130/part-00180-4b4e6876-7466-49a9-940f-834dab87ccde.c000.csv.gz",
  "https://bfppub.z5.web.core.windows.net/2026-11-12/global-buildings.geojsonl/RegionName=Brazil/quadkey=211022131/part-00127-4b4e6876-7466-49a9-940f-834dab87ccde.c000.csv.gz",
  "https://bfppub.z5.web.core.windows.net/2026-11-12/global-buildings.geojsonl/RegionName=Brazil/quadkey=211022132/part-00065-4b4e6876-7466-49a9-940f-834dab87ccde.c000.csv.gz",
  "https://bfppub.z5.web.core.windows.net/2026-11-12/global-buildings.geojsonl/RegionName=Brazil/quadkey=211022133/part-00004-4b4e6876-7466-49a9-940f-834dab87ccde.c000.csv.gz",
];

function parseArgs(args: string[]) {
  const out: Record<string, string> = {};
  for (let i = 0; i < args.length; i++) {
    if (args[i].startsWith("--") && args[i + 1]) {
      out[args[i]] = args[i + 1];
      i++;
    }
  }
  return out;
}

async function ensureDownloads(cacheDir: string) {
  await Deno.mkdir(cacheDir, { recursive: true });
  for (const url of QUADKEY_URLS) {
    const name = url.split("/").pop()!;
    const path = `${cacheDir}/${name}`;
    try {
      await Deno.stat(path);
      console.error(`cached ${name}`);
    } catch {
      console.error(`downloading ${name} ...`);
      const res = await fetch(url);
      if (!res.ok) throw new Error(`download failed ${res.status} ${url}`);
      const buf = new Uint8Array(await res.arrayBuffer());
      await Deno.writeFile(path, buf);
    }
  }
}

async function run(cmd: string, args: string[]) {
  const p = new Deno.Command(cmd, { args, stdout: "piped", stderr: "piped" });
  const out = await p.output();
  const text = new TextDecoder().decode(out.stdout) +
    new TextDecoder().decode(out.stderr);
  if (!out.success) {
    console.error(text);
    throw new Error(`${cmd} failed with code ${out.code}`);
  }
  console.error(text);
  return out;
}

async function main() {
  const args = parseArgs(Deno.args);
  const cacheDir = args["--cache-dir"] ??
    "/tmp/opencode/ms-buildings/brazil_quadkeys";
  const output = args["--output"] ??
    "/tmp/opencode/ms-buildings/buildings.pmtiles";
  const geojson = args["--geojson"] ??
    "/tmp/opencode/ms-buildings/buildings_filtered.geojson";
  const tippecanoe = Deno.env.get("TIPPECANOE_BIN") ??
    "/tmp/tippecanoe/tippecanoe";
  const pmtiles = Deno.env.get("PMTILES_BIN") ?? "/usr/local/bin/pmtiles";

  await ensureDownloads(cacheDir);
  console.error("filtering ...");
  const res = await filterToGeoJSON(cacheDir, geojson, TARGET_BBOX, 6);
  console.error(JSON.stringify(res));

  console.error("building PMTiles ...");
  await Deno.remove(output).catch(() => {});
  await run(tippecanoe, [
    "-o",
    output,
    "-l",
    "buildings",
    "-n",
    "Pontual buildings",
    "-N",
    "Microsoft GlobalMLBuildingFootprints, CDLA-Permissive-2.0",
    "-Z12",
    "-z15",
    "--drop-densest-as-needed",
    geojson,
  ]);

  console.error("verifying ...");
  await run(pmtiles, ["verify", output]);

  const st = await Deno.stat(output);
  console.log(JSON.stringify({ output, bytes: st.size }, null, 2));
}

if (import.meta.main) await main();
