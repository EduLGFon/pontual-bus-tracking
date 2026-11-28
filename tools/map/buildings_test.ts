import { assertEquals } from "@std/assert";
import {
  bboxIntersects,
  geomBBox,
  mapProperties,
  TARGET_BBOX,
} from "./buildings/filter_buildings.ts";

Deno.test("TARGET_BBOX matches expected city bbox", () => {
  assertEquals(TARGET_BBOX.minLon, -40.46);
  assertEquals(TARGET_BBOX.minLat, -19.20);
  assertEquals(TARGET_BBOX.maxLon, -39.50);
  assertEquals(TARGET_BBOX.maxLat, -18.39);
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
