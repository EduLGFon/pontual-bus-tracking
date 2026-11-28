// Snapshot and membership index tests. Covers the single-pass grouping
// used by tick and snapshot generation, and the direct published-count
// path for /v1/live.
import { assert, assertEquals } from "@std/assert";
import { buildSnapshot } from "../src/domain/snapshot.ts";
import type { SnapshotRow } from "../src/domain/snapshot.ts";
import { addVehicle, membersByVehicle } from "../src/domain/store.ts";
import type { Store } from "../src/domain/store.ts";
import type { Trip, Vehicle } from "../src/domain/types.ts";
import { createStore } from "../src/state/store.ts";
import { livePayload, snapshotRows } from "../src/state/snapshots.ts";

function trip(over: Partial<Trip>): Trip {
  return {
    deviceId: "a",
    tripKey: "k",
    lineId: 7,
    vehicleId: 1,
    startedAtMs: 0,
    lastSeenAtMs: 9000,
    seq: 1,
    lat: -18.72,
    lng: -39.85,
    speedMps: 8,
    heading: 90,
    accuracyM: 10,
    batteryPct: 80,
    charging: false,
    role: "L",
    movingTicks: 1,
    stillTicks: 0,
    coherenceFail: 0,
    strikes: 0,
    ledS: 0,
    offRoute: false,
    ...over,
  };
}

function vehicle(over: Partial<Vehicle>): Vehicle {
  return {
    id: 1,
    lineId: 7,
    lat: -18.72,
    lng: -39.85,
    heading: 90,
    speedMps: 8,
    paceMps: 8,
    fixAtMs: 9500,
    leaderDeviceId: "a",
    nextLeaderDeviceId: null,
    lastElectAtMs: 0,
    updatedAtMs: 9500,
    ...over,
  };
}

Deno.test("membersByVehicle groups alive trips once", () => {
  const store: Store = createStore();
  store.trips.set("a", trip({ deviceId: "a", vehicleId: 1 }));
  store.trips.set("b", trip({ deviceId: "b", vehicleId: 1 }));
  store.trips.set("c", trip({ deviceId: "c", vehicleId: 2 }));
  store.trips.set("stale", trip({ deviceId: "stale", lastSeenAtMs: 1000 }));
  store.trips.set("pending", trip({ deviceId: "pending", lastSeenAtMs: null }));

  const grouped = membersByVehicle(store, 10000, 5);
  assertEquals(grouped.get(1)?.map((t) => t.deviceId), ["a", "b"]);
  assertEquals(grouped.get(2)?.map((t) => t.deviceId), ["c"]);
  assertEquals(grouped.size, 2);
});

Deno.test("snapshotRows caps members from the grouped index", () => {
  const store: Store = createStore();
  addVehicle(store, vehicle({ id: 1 }));
  for (const deviceId of ["a", "b", "c", "d"]) {
    store.trips.set(deviceId, trip({ deviceId, vehicleId: 1 }));
  }
  const rows = snapshotRows(store, 7, 10000, 120, 300);
  assertEquals(rows.length, 1);
  assertEquals(rows[0][5], 3);
});

Deno.test("snapshotRows emits a 9-field row with trust from alive members", () => {
  const store: Store = createStore();
  addVehicle(store, vehicle({ id: 1 }));
  store.trips.set("a", trip({ deviceId: "a", vehicleId: 1 }));
  store.trips.set("b", trip({ deviceId: "b", vehicleId: 1 }));
  // Stale members are not alive and must not raise trust.
  store.trips.set(
    "stale",
    trip({ deviceId: "stale", vehicleId: 1, lastSeenAtMs: 1000 }),
  );

  const rows = snapshotRows(store, 7, 10000, 120, 300);
  assertEquals(rows.length, 1);
  assertEquals(rows[0].length, 9);
  assertEquals(rows[0][8], 2);
  const text = JSON.stringify(rows);
  for (const key of ["deviceId", "tripKey", "batteryPct", "accuracyM"]) {
    assert(!text.includes(key), `snapshot leaked ${key}`);
  }
});

Deno.test("snapshot trust follows the member-quality rule", () => {
  const v = vehicle({ id: 1 });
  const withMembers = (members: Trip[]): number | undefined =>
    buildSnapshot([v], new Map([[1, members]]), 7, 10000, 120).v[0][8];
  const members = (...over: Partial<Trip>[]): Trip[] =>
    over.map((o, i) => trip({ deviceId: `d${i}`, ...o }));

  assertEquals(withMembers([]), 0);
  assertEquals(withMembers(members({})), 1);
  assertEquals(withMembers(members({}, {})), 2);
  // Cap at 2 even when more riders are alive.
  assertEquals(withMembers(members({}, {}, {})), 2);
  // Best (lowest) accuracy above 40 costs one level; 40 itself is fine.
  assertEquals(withMembers(members({ accuracyM: 45 }, { accuracyM: 50 })), 1);
  assertEquals(withMembers(members({ accuracyM: 40 }, { accuracyM: 50 })), 2);
  // Any coherence failure costs one level, clamped at 0 for one member.
  assertEquals(withMembers(members({ coherenceFail: 1 })), 0);
  assertEquals(withMembers(members({}, { coherenceFail: 2 })), 1);
});

Deno.test("snapshot rows with 7, 8 and 9 fields all parse", () => {
  const legacy7: SnapshotRow = [1, -18.72, -39.85, 90, 28.8, 2, 5];
  const legacy8: SnapshotRow = [1, -18.72, -39.85, 90, 28.8, 2, 5, 28.8];
  const current9: SnapshotRow = [1, -18.72, -39.85, 90, 28.8, 2, 5, 28.8, 2];

  assertEquals(legacy7.length, 7);
  assertEquals(legacy7[6], 5);
  assertEquals(legacy8.length, 8);
  assertEquals(legacy8[7], 28.8);
  assertEquals(current9.length, 9);
  assertEquals(current9[8], 2);
  assertEquals(JSON.parse(JSON.stringify(legacy7)), [
    1,
    -18.72,
    -39.85,
    90,
    28.8,
    2,
    5,
  ]);
  assertEquals(JSON.parse(JSON.stringify(legacy8)), [
    1,
    -18.72,
    -39.85,
    90,
    28.8,
    2,
    5,
    28.8,
  ]);
  assertEquals(JSON.parse(JSON.stringify(current9)), [
    1,
    -18.72,
    -39.85,
    90,
    28.8,
    2,
    5,
    28.8,
    2,
  ]);
});

Deno.test("livePayload counts only published vehicles", () => {
  const store: Store = createStore();
  addVehicle(store, vehicle({ id: 1, lineId: 7, fixAtMs: 9500 }));
  addVehicle(store, vehicle({ id: 2, lineId: 7, fixAtMs: 9500 }));
  // Age 121 s exceeds the 120 s TTL.
  addVehicle(store, vehicle({ id: 3, lineId: 8, fixAtMs: 0 }));
  // Empty line id with no vehicle must not appear.
  store.byLine.set(9, new Set());

  const { body } = livePayload(store, 121000, 120);
  assertEquals(body, JSON.stringify([[7, 2]]));
  assert(!body.includes("lineId"));
});
