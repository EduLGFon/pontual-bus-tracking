import { assertEquals, assertExists } from "@std/assert";
import {
  attr,
  bufferWay,
  buildFeatures,
  clamp,
  isBridgeWay,
  parseNodes,
  parseNum,
  parseWays,
  wayHeight,
  wayWidth,
} from "./build.ts";

const SAMPLE_XML = `<?xml version="1.0"?>
<osm>
 <node id="1" lat="-18.72" lon="-39.86"/>
 <node id="2" lat="-18.72" lon="-39.85"/>
 <node id="3" lat="-18.73" lon="-39.86"/>
 <way id="10">
   <nd ref="1"/><nd ref="2"/>
   <tag k="bridge" v="viaduct"/>
   <tag k="highway" v="primary"/>
   <tag k="layer" v="1"/>
   <tag k="lanes" v="2"/>
 </way>
 <way id="11">
   <nd ref="2"/><nd ref="3"/>
   <tag k="highway" v="residential"/>
 </way>
 <way id="12">
   <nd ref="1"/><nd ref="3"/>
   <tag k="bridge" v="yes"/>
   <tag k="height" v="12 m"/>
   <tag k="width" v="6"/>
 </way>
</osm>`;

Deno.test("parseNodes reads nodes", () => {
  const m = parseNodes(SAMPLE_XML);
  assertEquals(m.size, 3);
  assertEquals(m.get("1")?.lat, -18.72);
});

Deno.test("parseWays reads ways and tags", () => {
  const ws = parseWays(SAMPLE_XML);
  assertEquals(ws.length, 3);
  assertEquals(ws[0].tags["bridge"], "viaduct");
});

Deno.test("isBridgeWay filters", () => {
  const ws = parseWays(SAMPLE_XML);
  const bridges = ws.filter(isBridgeWay);
  assertEquals(bridges.length, 2);
});

Deno.test("attr", () => {
  assertEquals(attr('<tag k="a" v="b"/>', "k"), "a");
});

Deno.test("parseNum", () => {
  assertEquals(parseNum("12 m"), 12);
  assertEquals(parseNum(null), null);
});

Deno.test("wayWidth lanes", () => {
  const ws = parseWays(SAMPLE_XML);
  assertEquals(wayWidth(ws[0].tags), 9); // 2*3.5+2=9
});

Deno.test("wayWidth width tag clamped", () => {
  const ws = parseWays(SAMPLE_XML);
  assertEquals(wayWidth(ws[2].tags), 6);
});

Deno.test("wayHeight layer fallback", () => {
  const ws = parseWays(SAMPLE_XML);
  assertEquals(wayHeight(ws[0].tags), 8); // 1*4+4
});

Deno.test("wayHeight height tag", () => {
  const ws = parseWays(SAMPLE_XML);
  assertEquals(wayHeight(ws[2].tags), 12);
});

Deno.test("wayHeight default", () => {
  assertEquals(wayHeight({}), 6);
});

Deno.test("clamp", () => {
  assertEquals(clamp(1, 3, 20), 3);
  assertEquals(clamp(25, 3, 20), 20);
});

Deno.test("bufferWay returns closed ring", () => {
  const ring = bufferWay([[-39.86, -18.72], [-39.85, -18.72]], 9);
  assertExists(ring);
  assertEquals(ring![0], ring![ring!.length - 1]);
  // 4 corners + close
  assertEquals(ring!.length, 5);
});

Deno.test("buildFeatures produces features", () => {
  const fc = buildFeatures([SAMPLE_XML]) as {
    type: string;
    features: unknown[];
  };
  assertEquals(fc.type, "FeatureCollection");
  assertEquals(fc.features.length, 2);
  const f = fc.features[0] as {
    properties: { height: number; min_height: number };
    geometry: { type: string };
  };
  assertEquals(f.properties.height, 8);
  assertEquals(f.properties.min_height, 6.8);
  assertEquals(f.geometry.type, "Polygon");
});

Deno.test("buildFeatures dedups across cells", () => {
  const fc = buildFeatures([SAMPLE_XML, SAMPLE_XML]) as { features: unknown[] };
  assertEquals(fc.features.length, 2);
});

Deno.test("wayWidth default", () => {
  assertEquals(wayWidth({}), 9);
});

Deno.test("wayHeight layer missing", () => {
  assertEquals(wayHeight({ layer: "abc" }), 6);
});
