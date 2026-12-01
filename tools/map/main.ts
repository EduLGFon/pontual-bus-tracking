// Offline map build tool. Downloads nothing in bulk from tile servers:
// it extracts a city bbox from the Protomaps daily planet build (a data
// file, not a tile endpoint) with the pmtiles CLI, then verifies and
// reports the size. See docs/maps.md.
// Run from tools/: deno task map-bbox | map-extract | map-verify | map-test.

const ROOT = new URL("../../", import.meta.url);
const MAP_DIR = new URL("./", import.meta.url);
const BBOX_URL = new URL("bbox.json", MAP_DIR);
const ROUTES_DIR = new URL("data/routes/", ROOT);

interface BboxFile {
  municipality: { south: number; north: number; west: number; east: number };
  extract_bbox: {
    min_lon: number;
    min_lat: number;
    max_lon: number;
    max_lat: number;
  };
  app_bounds: { south: number; north: number; west: number; east: number };
  protomaps_build: string;
  protomaps_url_pattern: string;
  pmtiles_cli: string;
}

export async function loadBbox(): Promise<BboxFile> {
  return JSON.parse(await Deno.readTextFile(BBOX_URL)) as BboxFile;
}

/** Result of the offline coverage check, used by tests and docs. */
export interface CoverageCheck {
  municipalityInsideExtract: boolean;
  appBoundsInsideExtract: boolean;
  routeFiles: number;
  routesInsideExtract: boolean;
  notes: string[];
}

/** Checks that the extract bbox covers the municipality, the app pan
 * bounds and every committed route trace. Pure except for file reads. */
export async function checkCoverage(bbox: BboxFile): Promise<CoverageCheck> {
  const notes: string[] = [];
  const e = bbox.extract_bbox;
  const m = bbox.municipality;
  const a = bbox.app_bounds;
  const inside = (south: number, north: number, west: number, east: number) =>
    west >= e.min_lon && east <= e.max_lon && south >= e.min_lat &&
    north <= e.max_lat;
  const municipalityInsideExtract = inside(m.south, m.north, m.west, m.east);
  if (!municipalityInsideExtract) {
    notes.push("municipality exceeds extract bbox");
  }
  const appBoundsInsideExtract = inside(a.south, a.north, a.west, a.east);
  if (!appBoundsInsideExtract) notes.push("app mapBounds exceeds extract bbox");
  // App pan bounds are intentionally tighter than the extract: the buffer
  // around them keeps context visible at the edges while panning.
  let routeFiles = 0;
  let routesInsideExtract = true;
  try {
    for await (const entry of Deno.readDir(ROUTES_DIR)) {
      if (!entry.isFile || !entry.name.endsWith(".geojson")) continue;
      routeFiles++;
      const text = await Deno.readTextFile(
        new URL(entry.name, ROUTES_DIR),
      );
      const geo = JSON.parse(text) as unknown;
      const pts = geometryCoords(geo);
      for (const [lon, lat] of pts) {
        if (
          lon < e.min_lon || lon > e.max_lon || lat < e.min_lat ||
          lat > e.max_lat
        ) {
          routesInsideExtract = false;
          notes.push(`${entry.name}: point outside extract bbox`);
          break;
        }
      }
    }
  } catch {
    notes.push("routes dir unreadable, skipped route check");
  }
  if (routeFiles === 0) {
    notes.push("no route traces committed yet, check reruns when they land");
  }
  return {
    municipalityInsideExtract,
    appBoundsInsideExtract,
    routeFiles,
    routesInsideExtract,
    notes,
  };
}

/** Collects every position from a GeoJSON geometry, feature or
 * collection. Unknown shapes yield no points (caller notes empty sets). */
export function geometryCoords(node: unknown): Array<[number, number]> {
  if (typeof node !== "object" || node === null) return [];
  const obj = node as Record<string, unknown>;
  if ("coordinates" in obj) return flattenCoords(obj.coordinates);
  if ("geometry" in obj) return geometryCoords(obj.geometry);
  if (Array.isArray(obj.features)) {
    return obj.features.flatMap((f) => geometryCoords(f));
  }
  return [];
}

function flattenCoords(node: unknown): Array<[number, number]> {
  if (!Array.isArray(node)) return [];
  if (typeof node[0] === "number" && typeof node[1] === "number") {
    return [[node[0] as number, node[1] as number]];
  }
  const out: Array<[number, number]> = [];
  for (const child of node) out.push(...flattenCoords(child));
  return out;
}

/** Resolves the pmtiles CLI: PMTILES_BIN when set, else a PATH lookup
 * of "pmtiles". Read lazily so commands that never spawn a subprocess
 * need no env permission. */
function pmtilesBin(): string {
  try {
    return Deno.env.get("PMTILES_BIN") ?? "pmtiles";
  } catch {
    return "pmtiles";
  }
}

/** Help printed when the CLI is missing instead of a stack trace. Pure,
 * so tests pin the wording. */
export function missingBinHelp(
  bin: string,
  cliVersion: string,
  args: string[],
): string {
  return [
    `pmtiles CLI not found (tried "${bin}").`,
    `Install pmtiles ${cliVersion} and put it on PATH:`,
    "  curl -sSfLO https://github.com/protomaps/go-pmtiles/releases/download/v1.31.2/go-pmtiles_1.31.2_Linux_x86_64.tar.gz",
    "  tar xzf go-pmtiles_1.31.2_Linux_x86_64.tar.gz pmtiles",
    "  sudo install pmtiles /usr/local/bin/pmtiles",
    "Or point PMTILES_BIN at the binary instead of using PATH.",
    "You can also run the step manually once the binary exists:",
    `  ${args.join(" ")}`,
  ].join("\n");
}

/** Runs the pmtiles CLI, printing install help and returning 1 when the
 * binary is missing. Returns the process exit code otherwise. */
async function runPmtiles(
  bin: string,
  args: string[],
  cliVersion: string,
): Promise<number> {
  try {
    const proc = new Deno.Command(bin, {
      args,
      stdout: "inherit",
      stderr: "inherit",
    });
    return (await proc.output()).code;
  } catch (e) {
    if (e instanceof Deno.errors.NotFound) {
      console.error(missingBinHelp(bin, cliVersion, [bin, ...args]));
      return 1;
    }
    throw e;
  }
}

/** Base URL of the Protomaps daily planet builds. Old dates are
 * deleted after a few days, so a hard pin breaks every deploy. */
export const PROTOMAPS_BUILD_BASE = "https://build.protomaps.com/";

/** How many days back to look for a published build. */
export const BUILD_LOOKBACK_DAYS = 30;

/** Formats [date] as the YYYYMMDD name used by Protomaps builds (UTC). */
export function buildDateName(date: Date): string {
  return date.toISOString().slice(0, 10).replaceAll("-", "");
}

/** Candidate build dates from [today] backwards, newest first. Pure, so
 * tests can pin the clock. */
export function buildCandidates(today: Date, days: number): string[] {
  const out: string[] = [];
  for (let i = 0; i < days; i++) {
    const d = new Date(
      Date.UTC(
        today.getUTCFullYear(),
        today.getUTCMonth(),
        today.getUTCDate() - i,
      ),
    );
    out.push(buildDateName(d));
  }
  return out;
}

/** True for a real calendar date in the YYYYMMDD build naming. */
export function isBuildDate(value: string): boolean {
  if (!/^\d{8}$/.test(value)) return false;
  const date = new Date(
    `${value.slice(0, 4)}-${value.slice(4, 6)}-${value.slice(6, 8)}T00:00:00Z`,
  );
  return !Number.isNaN(date.getTime()) && buildDateName(date) === value;
}

/** True when a HEAD probe of [date] answers 200/206. Missing builds are
 * 403/404 on the Cloudflare bucket; anything else fails loudly. */
async function buildExists(
  date: string,
  fetchImpl: typeof fetch,
): Promise<boolean> {
  const url = `${PROTOMAPS_BUILD_BASE}${date}.pmtiles`;
  const res = await fetchImpl(url, { method: "HEAD" });
  await res.body?.cancel();
  if (res.status === 200 || res.status === 206) return true;
  if (res.status === 403 || res.status === 404) return false;
  throw new Error(
    `Protomaps build probe failed for ${date}: HTTP ${res.status}`,
  );
}

export interface ResolveBuildOptions {
  /** Explicit YYYYMMDD pin from PROTOMAPS_BUILD, when set. */
  pin?: string;
  now?: Date;
  lookbackDays?: number;
  fetchImpl?: typeof fetch;
}

/** Resolves the Protomaps build to extract: an explicit pin wins, then the
 * bbox pin when it is not "latest", then the newest published date. */
export async function resolveBuildDate(
  bbox: BboxFile,
  opts: ResolveBuildOptions = {},
): Promise<string> {
  const pin = opts.pin?.trim() || bbox.protomaps_build.trim();
  if (pin && pin !== "latest") {
    if (!isBuildDate(pin)) {
      throw new Error(
        `invalid Protomaps build date "${pin}" (expected YYYYMMDD or "latest")`,
      );
    }
    return pin;
  }
  const fetchImpl = opts.fetchImpl ?? fetch;
  const days = opts.lookbackDays ?? BUILD_LOOKBACK_DAYS;
  for (const date of buildCandidates(opts.now ?? new Date(), days)) {
    if (await buildExists(date, fetchImpl)) return date;
  }
  throw new Error(
    `no Protomaps build published in the last ${days} days; ` +
      `check ${PROTOMAPS_BUILD_BASE} and set PROTOMAPS_BUILD to pin one`,
  );
}

/** Exact pmtiles extract command for a resolved build. Printed by
 * map-extract and run when the pmtiles CLI is on PATH. */
export function extractCommand(
  bbox: BboxFile,
  out: string,
  build: string,
  maxzoom?: number,
): string[] {
  const e = bbox.extract_bbox;
  const url = `${PROTOMAPS_BUILD_BASE}${build}.pmtiles`;
  const args = [
    "pmtiles",
    "extract",
    url,
    out,
    `--bbox=${e.min_lon},${e.min_lat},${e.max_lon},${e.max_lat}`,
  ];
  if (maxzoom !== undefined) args.push(`--maxzoom=${maxzoom}`);
  return args;
}

async function main(): Promise<void> {
  const cmd = Deno.args[0] ?? "bbox";
  const bbox = await loadBbox();
  if (cmd === "bbox") {
    const c = await checkCoverage(bbox);
    console.log(
      JSON.stringify({ extract_bbox: bbox.extract_bbox, ...c }, null, 2),
    );
    if (!c.municipalityInsideExtract || !c.routesInsideExtract) Deno.exit(1);
  } else if (cmd === "extract") {
    const out = Deno.args[1] ?? "sao_mateus.pmtiles";
    const maxzoom = Deno.args[2] !== undefined
      ? Number(Deno.args[2])
      : undefined;
    const pin = Deno.env.get("PROTOMAPS_BUILD") ?? undefined;
    const build = await resolveBuildDate(bbox, { pin });
    const args = extractCommand(bbox, out, build, maxzoom);
    const bin = pmtilesBin();
    console.log(`protomaps build: ${build}`);
    console.log([bin, ...args.slice(1)].join(" "));
    const code = await runPmtiles(bin, args.slice(1), bbox.pmtiles_cli);
    if (code !== 0) Deno.exit(code);
    const stat = await Deno.stat(out);
    console.log(`wrote ${out}: ${(stat.size / 1048576).toFixed(1)} MB`);
  } else if (cmd === "verify") {
    const file = Deno.args[1] ?? "sao_mateus.pmtiles";
    const bin = pmtilesBin();
    for (const sub of [[bin, "verify", file], [bin, "show", file]]) {
      const code = await runPmtiles(sub[0], sub.slice(1), bbox.pmtiles_cli);
      if (code !== 0) Deno.exit(code);
    }
    const stat = await Deno.stat(file);
    console.log(`size: ${(stat.size / 1048576).toFixed(1)} MB`);
  } else {
    console.log(
      "usage: map/main.ts [bbox|extract [out] [maxzoom]|verify [file]]",
    );
    Deno.exit(2);
  }
}

if (import.meta.main) await main();
