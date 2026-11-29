import { assertEquals } from "@std/assert";
import {
  APP_BOUNDS,
  bboxIntersects,
  filterFeatures,
  geomBBox,
  geometryAreaM2,
  keepFeature,
  mapProperties,
  MIN_AREA_M2,
  TARGET_BBOX,
} from "./filter_buildings.ts";

Deno.test("TARGET_BBOX matches app bounds", () => {
  assertEquals(TARGET_BBOX.minLon, -40.25);
  assertEquals(TARGET_BBOX.minLat, -19.05);
  assertEquals(TARGET_BBOX.maxLon, -39.55);
  assertEquals(TARGET_BBOX.maxLat, -18.4);
  assertEquals(APP_BOUNDS, TARGET_BBOX);
});

Deno.test("bboxIntersects returns true for overlapping boxes", () => {
  const a = { minLon: -40.5, minLat: -19.3, maxLon: -40.0, maxLat: -19.0 };
  const b = { minLon: -40.2, minLat: -19.1, maxLon: -39.8, maxLat: -18.8 };
  assertEquals(bboxIntersects(a, b), true);
});

Deno.test("bboxIntersects returns false for disjoint boxes", () => {
  const a = { minLon: -41.0, minLat: -20.0, maxLon: -40.5, maxLat: -19.5 };
  const b = { minLon: -40.4, minLat: -19.0, maxLon: -39.5, maxLat: -18.0 };
  assertEquals(bboxIntersects(a, b), false);
});

Deno.test("geomBBox computes bbox from nested coordinates", () => {
  const coords = [[[-39.7, -19.2], [-39.7, -19.1], [-39.6, -19.1], [
    -39.7,
    -19.2,
  ]]];
  const bb = geomBBox(coords);
  assertEquals(bb, {
    minLon: -39.7,
    minLat: -19.2,
    maxLon: -39.6,
    maxLat: -19.1,
  });
});

Deno.test("mapProperties applies height fallback and min_height", () => {
  const p1 = mapProperties({ height: null, confidence: 0.9 });
  assertEquals(p1.height, 5);
  assertEquals(p1.min_height, 0);
  assertEquals(p1.confidence, 0.9);

  const p2 = mapProperties({ height: 12.3, confidence: 0.8 });
  assertEquals(p2.height, 12.3);
  assertEquals(p2.min_height, 0);
  assertEquals(p2.confidence, 0.8);

  const p3 = mapProperties({});
  assertEquals(p3.height, 5);
  assertEquals(p3.min_height, 0);
  assertEquals(p3.confidence, null);
});

Deno.test("keepFeature drops low confidence and tiny area", () => {
  const big = [
    [-40.0, -19.0],
    [-40.0, -18.99],
    [-39.99, -18.99],
    [-39.99, -19.0],
    [-40.0, -19.0],
  ];
  const lowConf = {
    properties: { confidence: 0.5 },
    geometry: { type: "Polygon", coordinates: [big] },
  };
  assertEquals(keepFeature(lowConf as never), false);

  // A genuinely sub-10 m2 footprint must be dropped.
  const tiny = {
    properties: { confidence: 0.9 },
    geometry: {
      type: "Polygon",
      coordinates: [[
        [-40.0, -19.0],
        [-40.0, -18.99998],
        [-39.99998, -18.99998],
        [-39.99998, -19.0],
        [-40.0, -19.0],
      ]],
    },
  };
  assertEquals(geometryAreaM2(tiny.geometry) < MIN_AREA_M2, true);
  assertEquals(keepFeature(tiny as never), false);

  const good = {
    properties: { confidence: 0.9 },
    geometry: { type: "Polygon", coordinates: [big] },
  };
  assertEquals(geometryAreaM2(good.geometry) >= MIN_AREA_M2, true);
  assertEquals(keepFeature(good as never), true);
});

Deno.test("filterFeatures maps properties", () => {
  const big = [
    [-40.0, -19.0],
    [-40.0, -18.99],
    [-39.99, -18.99],
    [-39.99, -19.0],
    [-40.0, -19.0],
  ];
  const input = [{
    properties: { height: 7, confidence: 0.9 },
    geometry: { type: "Polygon", coordinates: [big] },
  }];
  const out = filterFeatures(input as never[]);
  assertEquals(out.length, 1);
  assertEquals(
    (out[0] as { properties: Record<string, unknown> }).properties.height,
    7,
  );
  assertEquals(
    (out[0] as { properties: Record<string, unknown> }).properties.min_height,
    0,
  );
});
