#!/usr/bin/env -S deno run --allow-read --allow-write
/**
 * Filter Microsoft GlobalMLBuildingFootprints GeoJSONL (from quadkey .csv.gz
 * files) to a target bbox and emit a GeoJSON FeatureCollection.
 *
 * Defaults to the app pan bounds (see tools/map/bbox.json `app_bounds`), which
 * keeps the archive compact. Drops low-confidence and tiny footprints.
 */

export const APP_BOUNDS = {
  minLon: -40.25,
  minLat: -19.05,
  maxLon: -39.55,
  maxLat: -18.4,
};

// Backwards/alternate names for the same default bbox.
export const TARGET_BBOX = APP_BOUNDS;
export const DEFAULT_BBOX = APP_BOUNDS;
export const APP_BBOX = APP_BOUNDS;

// Wider municipality/extract bbox (kept for reference, not the default).
export const CITY_BBOX = {
  minLon: -40.46,
  minLat: -19.2,
  maxLon: -39.5,
  maxLat: -18.39,
};
export const MUNICIPALITY_BBOX = CITY_BBOX;
export const EXTRACT_BBOX = CITY_BBOX;

export const MIN_CONFIDENCE = 0.7;
export const MIN_AREA_M2 = 10;

export function bboxIntersects(
  b1: { minLon: number; minLat: number; maxLon: number; maxLat: number },
  b2: { minLon: number; minLat: number; maxLon: number; maxLat: number },
): boolean {
  return !(
    b2.maxLon < b1.minLon ||
    b2.minLon > b1.maxLon ||
    b2.maxLat < b1.minLat ||
    b2.minLat > b1.maxLat
  );
}

export function geomBBox(coords: unknown): {
  minLon: number;
  minLat: number;
  maxLon: number;
  maxLat: number;
} | null {
  let minLon = Infinity,
    minLat = Infinity,
    maxLon = -Infinity,
    maxLat = -Infinity;
  function walk(c: unknown) {
    if (!Array.isArray(c)) return;
    if (c.length >= 2 && typeof c[0] === "number" && typeof c[1] === "number") {
      const lon = c[0] as number,
        lat = c[1] as number;
      if (lon < minLon) minLon = lon;
      if (lon > maxLon) maxLon = lon;
      if (lat < minLat) minLat = lat;
      if (lat > maxLat) maxLat = lat;
      return;
    }
    for (const child of c) walk(child);
  }
  walk(coords);
  if (!isFinite(minLon)) return null;
  return { minLon, minLat, maxLon, maxLat };
}

function ringAreaM2(ring: unknown): number {
  if (!Array.isArray(ring) || ring.length < 3) return 0;
  const pts: [number, number][] = [];
  for (const c of ring) {
    if (
      Array.isArray(c) && c.length >= 2 && typeof c[0] === "number" &&
      typeof c[1] === "number"
    ) {
      pts.push([c[0] as number, c[1] as number]);
    }
  }
  if (pts.length < 3) return 0;
  const latAvg = pts.reduce((s, p) => s + p[1], 0) / pts.length;
  const kx = 111139 * Math.cos((latAvg * Math.PI) / 180);
  const ky = 111139;
  let sum = 0;
  for (let i = 0; i < pts.length; i++) {
    const j = (i + 1) % pts.length;
    const xi = pts[i][0] * kx, yi = pts[i][1] * ky;
    const xj = pts[j][0] * kx, yj = pts[j][1] * ky;
    sum += xi * yj - xj * yi;
  }
  return Math.abs(sum) / 2;
}

function polygonAreaM2(poly: unknown): number {
  if (!Array.isArray(poly) || poly.length === 0) return 0;
  let area = ringAreaM2(poly[0]);
  for (let i = 1; i < poly.length; i++) area -= ringAreaM2(poly[i]);
  return Math.max(0, area);
}

export function geometryAreaM2(geom: unknown): number {
  if (!geom || typeof geom !== "object") return 0;
  const g = geom as { type?: string; coordinates?: unknown };
  if (g.type === "Polygon") return polygonAreaM2(g.coordinates);
  if (g.type === "MultiPolygon" && Array.isArray(g.coordinates)) {
    return g.coordinates.reduce(
      (s: number, p: unknown) => s + polygonAreaM2(p),
      0,
    );
  }
  return 0;
}

// Aliases for area helpers.
export const areaM2 = geometryAreaM2;
export const featureAreaM2 = (f: { geometry?: unknown }) =>
  geometryAreaM2(f?.geometry);
export const geomAreaM2 = geometryAreaM2;

export function mapProperties(
  props: Record<string, unknown>,
): Record<string, unknown> {
  const rawHeight = props["height"];
  const height = (typeof rawHeight === "number" && rawHeight !== null)
    ? rawHeight
    : 5;
  const confidence = (props["confidence"] === undefined)
    ? null
    : props["confidence"];
  return {
    height,
    min_height: 0,
    confidence,
  };
}

export function keepFeature(
  feature: { properties?: Record<string, unknown>; geometry?: unknown },
  bbox: { minLon: number; minLat: number; maxLon: number; maxLat: number } =
    TARGET_BBOX,
): boolean {
  const geom = feature?.geometry as { coordinates?: unknown } | undefined;
  const bb = geomBBox(geom?.coordinates);
  if (!bb) return false;
  if (!bboxIntersects(bbox, bb)) return false;
  const props = (feature?.properties || {}) as Record<string, unknown>;
  const conf = props["confidence"];
  if (typeof conf === "number" && conf < MIN_CONFIDENCE) return false;
  const area = geometryAreaM2(feature?.geometry);
  if (area < MIN_AREA_M2) return false;
  return true;
}

// Aliases for the keep predicate.
export const shouldKeep = keepFeature;
export const filterFeature = keepFeature;
export const keepBuilding = keepFeature;

export function filterFeatures(
  features: unknown[],
  bbox: { minLon: number; minLat: number; maxLon: number; maxLat: number } =
    TARGET_BBOX,
): unknown[] {
  const out: unknown[] = [];
  for (const f of features) {
    const feat = f as {
      properties?: Record<string, unknown>;
      geometry?: unknown;
    };
    if (!keepFeature(feat, bbox)) continue;
    feat.properties = mapProperties(feat.properties || {});
    out.push(feat);
  }
  return out;
}

function roundCoord(n: unknown): unknown {
  if (typeof n !== "number") return n;
  return Math.round(n * 1e6) / 1e6;
}

function roundCoords(coords: unknown): unknown {
  if (!Array.isArray(coords)) return coords;
  if (
    coords.length >= 2 && typeof coords[0] === "number" &&
    typeof coords[1] === "number"
  ) {
    return [roundCoord(coords[0]), roundCoord(coords[1]), ...coords.slice(2)];
  }
  return coords.map(roundCoords);
}

function parseBBox(s: string): {
  minLon: number;
  minLat: number;
  maxLon: number;
  maxLat: number;
} {
  const parts = s.split(",").map((x) => Number(x.trim()));
  if (parts.length !== 4 || parts.some((n) => !isFinite(n))) {
    throw new Error("invalid bbox: expected minLon,minLat,maxLon,maxLat");
  }
  return {
    minLon: parts[0],
    minLat: parts[1],
    maxLon: parts[2],
    maxLat: parts[3],
  };
}

function parseArgs(args: string[]): {
  inputDir?: string;
  output?: string;
  bbox: { minLon: number; minLat: number; maxLon: number; maxLat: number };
  round: number;
} {
  const out: {
    inputDir?: string;
    output?: string;
    bbox: { minLon: number; minLat: number; maxLon: number; maxLat: number };
    round: number;
  } = { bbox: TARGET_BBOX, round: 6 };
  for (let i = 0; i < args.length; i++) {
    if (args[i] === "--input-dir" && args[i + 1]) {
      out.inputDir = args[i + 1];
      i++;
    } else if (args[i] === "--output" && args[i + 1]) {
      out.output = args[i + 1];
      i++;
    } else if (args[i] === "--bbox" && args[i + 1]) {
      out.bbox = parseBBox(args[i + 1]);
      i++;
    } else if (args[i] === "--round" && args[i + 1]) {
      out.round = Number(args[i + 1]);
      i++;
    }
  }
  return out;
}

export async function filterToGeoJSON(
  inputDir: string,
  output: string,
  bbox: { minLon: number; minLat: number; maxLon: number; maxLat: number } =
    TARGET_BBOX,
  round = 6,
): Promise<{ total: number; kept: number; count: number }> {
  const features: unknown[] = [];
  let total = 0;
  let kept = 0;
  for await (const entry of Deno.readDir(inputDir)) {
    if (!entry.isFile) continue;
    if (!entry.name.endsWith(".csv.gz")) continue;
    const path = `${inputDir}/${entry.name}`;
    console.error(`reading ${entry.name} ...`);
    const file = await Deno.open(path, { read: true });
    const ds = new DecompressionStream("gzip");
    const stream = file.readable.pipeThrough(ds);
    const text = await new Response(stream).text();
    const lines = text.split("\n");
    for (const line of lines) {
      const trimmed = line.trim();
      if (!trimmed) continue;
      total++;
      try {
        const feat = JSON.parse(trimmed) as {
          type: string;
          properties: Record<string, unknown>;
          geometry: { type: string; coordinates: unknown };
        };
        const bb = geomBBox(feat.geometry.coordinates);
        if (!bb) continue;
        if (!bboxIntersects(bbox, bb)) continue;
        if (!keepFeature(feat, bbox)) continue;
        feat.properties = mapProperties(feat.properties || {});
        if (round > 0) {
          feat.geometry.coordinates = roundCoords(feat.geometry.coordinates);
        }
        features.push(feat);
        kept++;
      } catch (e) {
        console.error(`skip bad line: ${e}`);
      }
    }
  }
  const fc = { type: "FeatureCollection", features };
  await Deno.writeTextFile(output, JSON.stringify(fc));
  console.log(
    JSON.stringify({ total, kept, count: features.length, output }, null, 2),
  );
  return { total, kept, count: features.length };
}

async function main() {
  const args = parseArgs(Deno.args);
  const inputDir = args.inputDir;
  const output = args.output;
  if (!inputDir || !output) {
    console.error(
      "Usage: --input-dir <dir> --output <file.geojson> [--bbox minLon,minLat,maxLon,maxLat]",
    );
    Deno.exit(2);
  }
  await filterToGeoJSON(inputDir, output, args.bbox, args.round);
}

if (import.meta.main) await main();
