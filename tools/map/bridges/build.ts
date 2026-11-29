#!/usr/bin/env -S deno run --allow-net --allow-read --allow-write --allow-run --allow-env
/**
 * Reproducible OSM bridge-deck generator.
 *
 * Fetches small pinned OSM cells via the OSM API (Overpass is currently 502),
 * parses ways tagged bridge, buffers each into a deck polygon, and builds a
 * PMTiles archive (layer id "bridges") via tippecanoe. XML is cached under
 * /tmp; never commit XML or PMTiles.
 */

export interface BBox {
  minLon: number;
  minLat: number;
  maxLon: number;
  maxLat: number;
}

export interface OsmNode {
  id: string;
  lat: number;
  lon: number;
}

export interface OsmWay {
  id: string;
  tags: Record<string, string>;
  nodes: string[];
}

export interface Cell {
  name: string;
  bbox: string; // minLon,minLat,maxLon,maxLat
}

export const CELLS: Cell[] = [
  { name: "centro", bbox: "-39.88,-18.74,-39.85,-18.71" },
  { name: "guriri", bbox: "-39.76,-18.80,-39.73,-18.77" },
  { name: "ufes", bbox: "-39.82,-18.70,-39.79,-18.67" },
  { name: "br101", bbox: "-39.86,-18.74,-39.83,-18.71" },
];

export function attr(s: string, name: string): string | null {
  const m = s.match(new RegExp(`${name}="([^"]*)"`));
  return m ? m[1] : null;
}

export function parseNodes(xml: string): Map<string, OsmNode> {
  const map = new Map<string, OsmNode>();
  const re = /<node\b[^>]*\/>/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(xml)) !== null) {
    const s = m[0];
    const id = attr(s, "id");
    const lat = attr(s, "lat");
    const lon = attr(s, "lon");
    if (id && lat && lon) {
      map.set(id, { id, lat: Number(lat), lon: Number(lon) });
    }
  }
  return map;
}

export function parseWays(xml: string): OsmWay[] {
  const ways: OsmWay[] = [];
  const re = /<way\b[^>]*>([\s\S]*?)<\/way>/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(xml)) !== null) {
    const openTag = m[0].slice(0, m[0].indexOf(">") + 1);
    const body = m[1];
    const id = attr(openTag, "id");
    if (!id) continue;
    const tags: Record<string, string> = {};
    const tagRe = /<tag\b[^>]*\/>/g;
    let tm: RegExpExecArray | null;
    while ((tm = tagRe.exec(body)) !== null) {
      const k = attr(tm[0], "k");
      const v = attr(tm[0], "v");
      if (k && v !== null) tags[k] = v;
    }
    const nodes: string[] = [];
    const ndRe = /<nd\b[^>]*\/>/g;
    let nm: RegExpExecArray | null;
    while ((nm = ndRe.exec(body)) !== null) {
      const r = attr(nm[0], "ref");
      if (r) nodes.push(r);
    }
    ways.push({ id, tags, nodes });
  }
  return ways;
}

export function isBridgeWay(w: OsmWay): boolean {
  return typeof w.tags["bridge"] === "string" && w.tags["bridge"].length > 0;
}

export function parseNum(v: unknown): number | null {
  if (v === null || v === undefined) return null;
  const m = String(v).match(/-?\d*\.?\d+/);
  if (!m) return null;
  const n = Number(m[0]);
  return Number.isFinite(n) ? n : null;
}

export function clamp(n: number, lo: number, hi: number): number {
  return Math.max(lo, Math.min(hi, n));
}

export function wayWidth(tags: Record<string, string>): number {
  const w = parseNum(tags["width"]);
  if (w !== null) return clamp(w, 4, 20);
  const lanes = parseNum(tags["lanes"]);
  if (lanes !== null) return clamp(lanes * 3.5 + 2, 4, 20);
  return 9;
}

export function wayHeight(tags: Record<string, string>): number {
  const h = parseNum(tags["height"]);
  if (h !== null) return clamp(h, 3, 20);
  if (tags["layer"] !== undefined) {
    const layer = parseNum(tags["layer"]);
    if (layer !== null) return clamp(layer * 4 + 4, 3, 20);
  }
  return 6;
}

export function bufferWay(
  lonlats: [number, number][],
  widthM: number,
): number[][] | null {
  if (lonlats.length < 2) return null;
  const originLat = lonlats.reduce((s, p) => s + p[1], 0) / lonlats.length;
  const originLon = lonlats.reduce((s, p) => s + p[0], 0) / lonlats.length;
  const cos = Math.cos((originLat * Math.PI) / 180);
  const toXY = (lon: number, lat: number): [number, number] => [
    (lon - originLon) * 111139 * cos,
    (lat - originLat) * 111139,
  ];
  const fromXY = (x: number, y: number): [number, number] => [
    originLon + x / (111139 * cos),
    originLat + y / 111139,
  ];
  const pts = lonlats.map((p) => toXY(p[0], p[1]));
  const n = pts.length;
  const half = widthM / 2;
  const segNormals: [number, number][] = [];
  for (let i = 0; i < n - 1; i++) {
    const dx = pts[i + 1][0] - pts[i][0];
    const dy = pts[i + 1][1] - pts[i][1];
    const len = Math.hypot(dx, dy) || 1;
    segNormals.push([-dy / len, dx / len]);
  }
  const unit = (x: number, y: number): [number, number] => {
    const l = Math.hypot(x, y) || 1;
    return [x / l, y / l];
  };
  const left: [number, number][] = [];
  const right: [number, number][] = [];
  for (let j = 0; j < n; j++) {
    let ux: number, uy: number;
    if (j === 0) {
      ux = segNormals[0][0];
      uy = segNormals[0][1];
    } else if (j === n - 1) {
      ux = segNormals[n - 2][0];
      uy = segNormals[n - 2][1];
    } else {
      const n1 = segNormals[j - 1];
      const n2 = segNormals[j];
      const mx = n1[0] + n2[0];
      const my = n1[1] + n2[1];
      if (Math.hypot(mx, my) < 1e-9) {
        ux = n2[0];
        uy = n2[1];
      } else {
        const u = unit(mx, my);
        ux = u[0];
        uy = u[1];
      }
    }
    let scale = 1;
    if (j > 0 && j < n - 1) {
      const n2 = segNormals[j];
      const dot = ux * n2[0] + uy * n2[1];
      if (dot > 1e-9) scale = Math.min(1 / dot, 4);
    }
    const ox = ux * half * scale;
    const oy = uy * half * scale;
    left.push([pts[j][0] + ox, pts[j][1] + oy]);
    right.push([pts[j][0] - ox, pts[j][1] - oy]);
  }
  const ringXY: [number, number][] = [...left, ...right.reverse()];
  // close
  if (
    ringXY[0][0] !== ringXY[ringXY.length - 1][0] ||
    ringXY[0][1] !== ringXY[ringXY.length - 1][1]
  ) {
    ringXY.push([ringXY[0][0], ringXY[0][1]]);
  }
  return ringXY.map((p) => {
    const ll = fromXY(p[0], p[1]);
    return [Number(ll[0].toFixed(6)), Number(ll[1].toFixed(6))];
  });
}

export function buildFeatures(
  xmls: string[],
): { type: string; features: unknown[] } {
  const seen = new Set<string>();
  const features: unknown[] = [];
  for (const xml of xmls) {
    const nodes = parseNodes(xml);
    const ways = parseWays(xml);
    for (const w of ways) {
      if (!isBridgeWay(w)) continue;
      if (seen.has(w.id)) continue;
      seen.add(w.id);
      const coords: [number, number][] = [];
      for (const ref of w.nodes) {
        const nd = nodes.get(ref);
        if (nd) coords.push([nd.lon, nd.lat]);
      }
      if (coords.length < 2) continue;
      const width = wayWidth(w.tags);
      const height = wayHeight(w.tags);
      const ring = bufferWay(coords, width);
      if (!ring) continue;
      features.push({
        type: "Feature",
        properties: {
          height,
          min_height: Number((height - 1.2).toFixed(2)),
        },
        geometry: {
          type: "Polygon",
          coordinates: [ring],
        },
      });
    }
  }
  return { type: "FeatureCollection", features };
}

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

async function ensureCell(cacheDir: string, cell: Cell) {
  await Deno.mkdir(cacheDir, { recursive: true });
  const path = `${cacheDir}/${cell.name}.xml`;
  try {
    await Deno.stat(path);
    console.error(`cached ${cell.name}`);
    return path;
  } catch {
    console.error(`fetching ${cell.name} ...`);
    const url = `https://api.openstreetmap.org/api/0.6/map?bbox=${cell.bbox}`;
    const res = await fetch(url, {
      headers: { "User-Agent": "pontual-bus-tracking/1.0 (bridges generator)" },
    });
    if (!res.ok) throw new Error(`fetch failed ${res.status} ${url}`);
    const text = await res.text();
    await Deno.writeTextFile(path, text);
    return path;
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
  const cacheDir = args["--cache-dir"] ?? "/tmp/opencode/osm-bridges";
  const output = args["--output"] ??
    "/tmp/opencode/osm-bridges/bridges.pmtiles";
  const geojson = args["--geojson"] ??
    "/tmp/opencode/osm-bridges/bridges.geojson";
  const tippecanoe = Deno.env.get("TIPPECANOE_BIN") ??
    "/tmp/tippecanoe/tippecanoe";
  const pmtiles = Deno.env.get("PMTILES_BIN") ?? "pmtiles";

  const xmls: string[] = [];
  for (const cell of CELLS) {
    const path = await ensureCell(cacheDir, cell);
    xmls.push(await Deno.readTextFile(path));
  }

  console.error("building geojson ...");
  const fc = buildFeatures(xmls);
  await Deno.writeTextFile(geojson, JSON.stringify(fc));
  console.error(`features: ${fc.features.length}`);

  console.error("building PMTiles ...");
  await Deno.remove(output).catch(() => {});
  await run(tippecanoe, [
    "-o",
    output,
    "-l",
    "bridges",
    "-n",
    "Pontual bridges",
    "-N",
    "OpenStreetMap contributors, ODbL",
    "-Z13",
    "-z16",
    geojson,
  ]);

  console.error("verifying ...");
  await run(pmtiles, ["verify", output]);

  const st = await Deno.stat(output);
  console.log(JSON.stringify({ output, bytes: st.size }, null, 2));
}

if (import.meta.main) await main();
