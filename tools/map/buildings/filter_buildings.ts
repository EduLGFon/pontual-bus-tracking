#!/usr/bin/env -S deno run --allow-read --allow-write
/**
 * Filter Microsoft GlobalMLBuildingFootprints GeoJSONL (from quadkey .csv.gz
 * files) to a target bbox and emit a GeoJSON FeatureCollection.
 */

export const TARGET_BBOX = {
  minLon: -40.46,
  minLat: -19.2,
  maxLon: -39.5,
  maxLat: -18.39,
};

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

export function mapProperties(
  props: Record<string, unknown>,
): Record<string, unknown> {
  const height = (props["height"] === null || props["height"] === undefined)
    ? 5
    : (typeof props["height"] === "number" ? props["height"] : 5);
  return {
    height,
    min_height: 0,
    confidence: props["confidence"] ?? null,
  };
}

function parseArgs(args: string[]): { inputDir?: string; output?: string } {
  const out: { inputDir?: string; output?: string } = {};
  for (let i = 0; i < args.length; i++) {
    if (args[i] === "--input-dir" && args[i + 1]) {
      out.inputDir = args[i + 1];
      i++;
    } else if (args[i] === "--output" && args[i + 1]) {
      out.output = args[i + 1];
      i++;
    }
  }
  return out;
}

async function main() {
  const args = parseArgs(Deno.args);
  const inputDir = args.inputDir;
  const output = args.output;
  if (!inputDir || !output) {
    console.error("Usage: --input-dir <dir> --output <file.geojson>");
    Deno.exit(2);
  }
  const features: unknown[] = [];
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
      try {
        const feat = JSON.parse(trimmed) as {
          type: string;
          properties: Record<string, unknown>;
          geometry: { type: string; coordinates: unknown };
        };
        const bb = geomBBox(feat.geometry.coordinates);
        if (!bb) continue;
        if (!bboxIntersects(TARGET_BBOX, bb)) continue;
        feat.properties = mapProperties(feat.properties || {});
        features.push(feat);
      } catch (e) {
        console.error(`skip bad line: ${e}`);
      }
    }
  }
  const fc = { type: "FeatureCollection", features };
  await Deno.writeTextFile(output, JSON.stringify(fc));
  console.log(JSON.stringify({ count: features.length, output }, null, 2));
}

if (import.meta.main) await main();
