// Pure attach tests. No DB, no clock injection beyond nowMs params.
import { assertEquals } from "@std/assert";
import { nearestVehicle } from "../src/domain/attach.ts";
import { defaultEngineConfig, type Vehicle } from "../src/domain/types.ts";

const cfg = defaultEngineConfig();
const NOW = 1_000_000;
const LINE = 7;
const HERE = { lat: -18.72, lng: -39.85 };

function vehicle(over: Partial<Vehicle> = {}): Vehicle {
  return {
    id: 1,
    lineId: LINE,
    lat: HERE.lat,
    lng: HERE.lng,
    heading: 90,
    speedMps: 8,
    paceMps: 8,
    fixAtMs: NOW,
    leaderDeviceId: "leader",
    nextLeaderDeviceId: null,
    lastElectAtMs: NOW,
    updatedAtMs: NOW,
    ...over,
  };
}

Deno.test("attach: same heading attaches", () => {
  const v = vehicle({ heading: 90 });
  const found = nearestVehicle(
    [v],
    LINE,
    HERE.lat,
    HERE.lng,
    8,
    90,
    NOW,
    cfg,
  );
  assertEquals(found?.id, 1);
});

Deno.test("attach: opposite heading is rejected", () => {
  const v = vehicle({ heading: 270 });
  const found = nearestVehicle(
    [v],
    LINE,
    HERE.lat,
    HERE.lng,
    8,
    90,
    NOW,
    cfg,
  );
  assertEquals(found, null);
});

Deno.test("attach: null trip heading is allowed", () => {
  const v = vehicle({ heading: 90 });
  const found = nearestVehicle(
    [v],
    LINE,
    HERE.lat,
    HERE.lng,
    8,
    null,
    NOW,
    cfg,
  );
  assertEquals(found?.id, 1);
});

Deno.test("attach: null vehicle heading is allowed", () => {
  const v = vehicle({ heading: null });
  const found = nearestVehicle(
    [v],
    LINE,
    HERE.lat,
    HERE.lng,
    8,
    90,
    NOW,
    cfg,
  );
  assertEquals(found?.id, 1);
});

Deno.test("attach: slight turn attaches", () => {
  const v = vehicle({ heading: 120 });
  const found = nearestVehicle(
    [v],
    LINE,
    HERE.lat,
    HERE.lng,
    8,
    90,
    NOW,
    cfg,
  );
  assertEquals(found?.id, 1);
});

Deno.test("attach: out-of-tolerance distance still rejects", () => {
  const v = vehicle({ heading: 90, lat: HERE.lat + 0.01 });
  const found = nearestVehicle(
    [v],
    LINE,
    HERE.lat,
    HERE.lng,
    8,
    90,
    NOW,
    cfg,
  );
  assertEquals(found, null);
});
