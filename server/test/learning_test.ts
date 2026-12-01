// Learning consumer integration tests: consent gating, first-trip route
// publication, corridor accumulation, DB-backed stop bins and cumulative
// dwell/travel stats. Non-DB cases use a stateful fake Sql tagged template
// that records queries; DB cases use TEST_DATABASE_URL.
import { assert, assertEquals } from "@std/assert";
import { decodePolyline, distM } from "../src/domain/geo.ts";
import { openDb } from "../src/db/client.ts";
import { LearningConsumer } from "../src/learning/consumer.ts";
import { predictEta } from "../src/learning/predictor.ts";
import {
  defaultLearningConfig,
  type LearningConfig,
} from "../src/learning/types.ts";
import { fakeSql } from "./learning_fake_sql.ts";

const ORIGIN = { lat: -18.7, lng: -39.85 };
const M_PER_DEG_LAT = 111320;
const M_PER_DEG_LNG = 111320 * Math.cos((ORIGIN.lat * Math.PI) / 180);

function at(eastM: number, northM = 0) {
  return {
    lat: ORIGIN.lat + northM / M_PER_DEG_LAT,
    lng: ORIGIN.lng + eastM / M_PER_DEG_LNG,
  };
}

function eastOf(lat: number, lng: number): number {
  void lat;
  return (lng - ORIGIN.lng) * M_PER_DEG_LNG;
}

function testConfig(overrides: Partial<LearningConfig> = {}): LearningConfig {
  return {
    ...defaultLearningConfig(),
    trimEndsS: 0,
    minSampleSpacingM: 0,
    minSampleSpacingS: 0,
    corridorCellM: 50,
    ...overrides,
  };
}

function consumerFor(
  cfg: LearningConfig,
  sql = fakeSql().sql,
  clock: { now: number } = { now: 0 },
): LearningConsumer {
  return new LearningConsumer({
    sql,
    config: () => cfg,
    now: () => clock.now,
  });
}

interface TripPoint {
  tMs: number;
  lat: number;
  lng: number;
  speedMps: number;
}

function runTrip(
  consumer: LearningConsumer,
  lineId: number,
  tripKey: string,
  points: TripPoint[],
  opts: { consentVersion: number; synthetic?: boolean } = { consentVersion: 2 },
  clock: { now: number } = { now: 0 },
): void {
  const first = points[0];
  consumer.handle({
    kind: "tripStarted",
    lineId,
    tripKey,
    startedAtMs: first.tMs,
    lat: first.lat,
    lng: first.lng,
    synthetic: opts.synthetic === true,
  }, opts);
  for (const p of points.slice(1)) {
    consumer.handle({
      kind: "fixAccepted",
      lineId,
      tripKey,
      atMs: p.tMs,
      lat: p.lat,
      lng: p.lng,
      speedMps: p.speedMps,
      heading: null,
      accuracyM: 5,
    }, opts);
  }
  clock.now = points[points.length - 1].tMs;
  consumer.handle({ kind: "tripEnded", lineId, tripKey, reason: "user" }, opts);
}

/** Moving points between two east offsets, every 50 m. */
function path(
  fromM: number,
  toM: number,
  startMs: number,
): TripPoint[] {
  const out: TripPoint[] = [];
  const dir = toM >= fromM ? 1 : -1;
  for (let d = fromM;; d += dir * 50) {
    const p = at(d);
    out.push({ tMs: startMs + out.length * 5000, ...p, speedMps: 10 });
    if (d === toM) break;
  }
  return out;
}

Deno.test("partial trips cover both halves of a line", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);

  for (let i = 0; i < 5; i++) {
    const half = i < 3 ? path(0, 400, 1_000_000 + i * 100_000) : path(
      400,
      800,
      1_000_000 + i * 100_000,
    );
    runTrip(consumer, 7, `trip-${i}`, half, { consentVersion: 2 }, clock);
  }
  await consumer.flush();

  const inserts = queries.filter((q) =>
    q.text.includes("insert into learned_routes")
  );
  // A route publishes after every contributing trip; the last one sees the
  // full corridor.
  const insert = inserts[inserts.length - 1];
  assert(insert, "expected a learned_routes insert");
  const polyline = insert.values[3] as string;
  const decoded = decodePolyline(polyline, 5);
  const east = decoded.map((p) => eastOf(p.lat, p.lng));
  assert(Math.min(...east) < 60, `polyline starts at ${Math.min(...east)}`);
  assert(Math.max(...east) > 740, `polyline ends at ${Math.max(...east)}`);
});

Deno.test("first contributing trip persists aggregates and publishes", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);

  runTrip(
    consumer,
    11,
    "short-trip",
    path(0, 150, 1_000_000),
    { consentVersion: 2 },
    clock,
  );
  await consumer.flush();

  assertEquals(
    queries.filter((q) => q.text.includes("insert into learning_route_cells"))
      .length,
    1,
  );
  assertEquals(
    queries.filter((q) => q.text.includes("insert into learning_route_edges"))
      .length,
    1,
  );
  assertEquals(
    queries.filter((q) => q.text.includes("insert into learning_route_state"))
      .length,
    1,
  );
  // There is no minimum trip count or corridor length gate: a short corridor
  // publishes on its first contributing trip.
  assertEquals(
    queries.filter((q) => q.text.includes("insert into learned_routes")).length,
    1,
  );
  // The ordinal projection always reads the persisted stops, even when this
  // trip created none.
  assert(
    queries.some((q) =>
      q.text.includes("select id, lat, lng from learned_stops")
    ),
  );
});

Deno.test("a synthetic trip contributes no aggregates", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);

  runTrip(
    consumer,
    12,
    "synthetic-trip",
    path(0, 400, 1_000_000),
    { consentVersion: 2, synthetic: true },
    clock,
  );
  await consumer.flush();

  for (
    const marker of [
      "insert into learning_route_cells",
      "insert into learning_route_edges",
      "insert into learning_route_state",
      "insert into learned_stops",
      "insert into learning_dwell_bins",
      "insert into learning_travel_bins",
      "insert into learning_passage_bins",
      "insert into learned_routes",
    ]
  ) {
    assertEquals(
      queries.filter((q) => q.text.includes(marker)).length,
      0,
      marker,
    );
  }
});

Deno.test("trip below minimum consent never contributes", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);

  for (let i = 0; i < 2; i++) {
    runTrip(
      consumer,
      7,
      `old-consent-${i}`,
      path(0, 400, 1_000_000 + i * 100_000),
      { consentVersion: 1 },
      clock,
    );
  }
  await consumer.flush();

  const writes = queries.filter((q) =>
    q.text.includes("insert into learning_route_cells") ||
    q.text.includes("insert into learning_route_edges") ||
    q.text.includes("insert into learning_route_state") ||
    q.text.includes("insert into learning_passage_bins") ||
    q.text.includes("insert into learned_routes")
  );
  assertEquals(
    writes.map((q) => q.text),
    [],
  );
});

Deno.test("predictEta counts a one-pass segment", async () => {
  // The consumer read helpers return any row with at least one sample, so a
  // one-pass segment is valid evidence rather than a fallback.
  const consumer = {
    segmentStats: () =>
      Promise.resolve({ p50: 60, p90: 90, count: 1, distanceM: 300 }),
    dwellStats: () => Promise.resolve(null),
  } as unknown as LearningConsumer;
  // Vehicle at the route start, target past stop "a": the loop consults
  // segmentStats(a, b) and dwellStats(a).
  const stops = [
    { id: "a", ...at(100) },
    { id: "b", ...at(300) },
  ];
  const route = [at(0), at(300)];
  const eta = await predictEta(
    consumer,
    defaultLearningConfig(),
    7,
    0,
    at(0).lat,
    at(0).lng,
    5,
    "b",
    stops,
    route,
    1_000_000,
  );
  assert(eta.sampleCount >= 1, `sampleCount was ${eta.sampleCount}`);
});

function singleDwellTrip(
  consumer: LearningConsumer,
  lineId: number,
  clock: { now: number },
): void {
  const t0 = 2_000_000;
  const p = at(0);
  runTrip(
    consumer,
    lineId,
    "dwell-trip",
    [
      { tMs: t0, ...p, speedMps: 0 },
      { tMs: t0 + 5000, ...p, speedMps: 0 },
      { tMs: t0 + 10_000, ...p, speedMps: 0 },
    ],
    { consentVersion: 2 },
    clock,
  );
}

Deno.test("a single dwell creates a stop and a dwell stat with count 1", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  singleDwellTrip(consumer, 8, clock);
  await consumer.flush();

  assertEquals(
    queries.filter((q) => q.text.includes("insert into learned_stops")).length,
    1,
  );
  assertEquals(
    queries.filter((q) => q.text.includes("insert into learning_dwell_bins"))
      .length,
    1,
  );
  const stats = queries.filter((q) =>
    q.text.includes("insert into stop_dwell_stats")
  );
  assertEquals(stats.length, 1);
  assertEquals(stats[0].values[3], 1);
});

/** Two dwells at 0 m and 100 m, 10 s apart. */
function segmentTrip(
  consumer: LearningConsumer,
  lineId: number,
  t0: number,
  tripKey: string,
  clock: { now: number },
): void {
  runTrip(
    consumer,
    lineId,
    tripKey,
    [
      { tMs: t0, ...at(0), speedMps: 0 },
      { tMs: t0 + 5000, ...at(0), speedMps: 0 },
      { tMs: t0 + 10_000, ...at(0), speedMps: 0 },
      { tMs: t0 + 20_000, ...at(100), speedMps: 0 },
      { tMs: t0 + 25_000, ...at(100), speedMps: 0 },
    ],
    { consentVersion: 2 },
    clock,
  );
}

Deno.test("a single segment creates a travel stat with count 1", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  segmentTrip(consumer, 10, 2_000_000, "segment-trip", clock);
  await consumer.flush();

  assertEquals(
    queries.filter((q) => q.text.includes("insert into learned_stops")).length,
    2,
  );
  // Ordinals are projected from the stops persisted in PostgreSQL, not from
  // a process-local cluster map.
  assert(
    queries.some((q) =>
      q.text.includes("select id, lat, lng from learned_stops")
    ),
  );
  assert(
    queries.some((q) => q.text.includes("update learned_stops set ordinal")),
  );
  const travel = queries.filter((q) =>
    q.text.includes("insert into learning_travel_bins")
  );
  assertEquals(travel.length, 1);
  const stats = queries.filter((q) =>
    q.text.includes("insert into segment_stats")
  );
  assertEquals(stats.length, 1);
  assertEquals(stats[0].values[6], 1);
  assert(
    (stats[0].values[9] as number) > 90 &&
      (stats[0].values[9] as number) < 110,
    `distance was ${stats[0].values[9]}`,
  );
  // The read helper serves that one-sample row instead of hiding it.
  const b = travel[0].values;
  const seg = await consumer.segmentStats(
    b[0] as number,
    b[1] as number,
    b[2] as string,
    b[3] as string,
    b[4] as number,
    b[5] as number,
  );
  assertEquals(seg?.count, 1);
});

Deno.test("two dwells in one bucket accumulate count and a cumulative p50", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  const t0 = 2_000_000;

  // 5 s dwell, then a 15 s dwell in the same 15-minute bucket and day. The
  // second recompute must read both bins, not replace the first batch.
  singleDwellTrip(consumer, 11, clock);
  runTrip(
    consumer,
    11,
    "long-dwell",
    [
      { tMs: t0 + 60_000, ...at(0), speedMps: 0 },
      { tMs: t0 + 65_000, ...at(0), speedMps: 0 },
      { tMs: t0 + 70_000, ...at(0), speedMps: 0 },
      { tMs: t0 + 75_000, ...at(0), speedMps: 0 },
      { tMs: t0 + 80_000, ...at(0), speedMps: 0 },
    ],
    { consentVersion: 2 },
    clock,
  );
  await consumer.flush();

  const stats = queries.filter((q) =>
    q.text.includes("insert into stop_dwell_stats")
  );
  assertEquals(stats.length, 2);
  const last = stats[1];
  assertEquals(last.values[3], 2);
  assertEquals(last.values[4], 5);
  assertEquals(last.values[5], 15);
});

Deno.test("a trip crossing midnight buckets each segment by its own timestamp", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  // 2026-01-01T02:59:50Z is 2025-12-31 23:59:50 in America/Sao_Paulo.
  const base = Date.UTC(2026, 0, 1, 2, 59, 50);

  runTrip(
    consumer,
    12,
    "midnight-trip",
    [
      { tMs: base, ...at(0), speedMps: 0 },
      { tMs: base + 5000, ...at(0), speedMps: 0 },
      { tMs: base + 10_000, ...at(0), speedMps: 0 },
      { tMs: base + 30_000, ...at(100), speedMps: 0 },
      { tMs: base + 35_000, ...at(100), speedMps: 0 },
    ],
    { consentVersion: 2 },
    clock,
  );
  await consumer.flush();

  const dwells = queries.filter((q) =>
    q.text.includes("insert into learning_dwell_bins")
  );
  assertEquals(
    dwells.map((q) => [q.values[1], q.values[2]]),
    [[95, 3], [0, 4]],
  );
  const travel = queries.filter((q) =>
    q.text.includes("insert into learning_travel_bins")
  );
  assertEquals(travel.length, 1);
  // The segment is bucketed at the destination arrival (after local midnight).
  assertEquals(travel[0].values[4], 0);
  assertEquals(travel[0].values[5], 4);
  // Passages use the dwell start, so the first visit stays on Wednesday and
  // the visit after local midnight moves to Thursday.
  const passages = queries.filter((q) =>
    q.text.includes("insert into learning_passage_bins")
  );
  assertEquals(
    passages.map((q) => [q.values[3], q.values[4]]),
    [[3, 1439], [4, 0]],
  );
});

Deno.test("a dwell visit records one passage at its local start minute", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  singleDwellTrip(consumer, 8, clock);
  await consumer.flush();

  const passages = queries.filter((q) =>
    q.text.includes("insert into learning_passage_bins")
  );
  assertEquals(passages.length, 1);
  // 2_000_000 ms is 1969-12-31 21:33:20 in Sao Paulo.
  assertEquals(passages[0].values[0], 8);
  assertEquals(passages[0].values[1], 0);
  assertEquals(typeof passages[0].values[2], "string");
  assertEquals(passages[0].values[3], 3);
  assertEquals(passages[0].values[4], 21 * 60 + 33);
});

Deno.test("consecutive dwells at one stop count as one passage", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  const t0 = 2_000_000;
  const p = at(0);
  runTrip(
    consumer,
    9,
    "double-dwell-trip",
    [
      { tMs: t0, ...p, speedMps: 0 },
      { tMs: t0 + 5000, ...p, speedMps: 0 },
      { tMs: t0 + 10_000, ...p, speedMps: 0 },
      { tMs: t0 + 15_000, ...at(100), speedMps: 10 },
      { tMs: t0 + 20_000, ...at(100), speedMps: 10 },
      { tMs: t0 + 25_000, ...p, speedMps: 0 },
      { tMs: t0 + 30_000, ...p, speedMps: 0 },
    ],
    { consentVersion: 2 },
    clock,
  );
  await consumer.flush();

  // The stop dwelled twice in this trip: two duration bins, but the dedup
  // visit list keeps a single passage.
  assertEquals(
    queries.filter((q) => q.text.includes("insert into learning_dwell_bins"))
      .length,
    2,
  );
  assertEquals(
    queries.filter((q) => q.text.includes("insert into learning_passage_bins"))
      .length,
    1,
  );
});

Deno.test("passage minutes accumulate across trips and read back", async () => {
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  singleDwellTrip(consumer, 10, clock);
  singleDwellTrip(consumer, 10, clock);
  await consumer.flush();

  const passages = queries.filter((q) =>
    q.text.includes("insert into learning_passage_bins")
  );
  assertEquals(passages.length, 2);
  const stopId = passages[0].values[2] as string;
  const binsByDay = await consumer.passageBins(stopId, [3, 4]);
  assertEquals(binsByDay.get(3), [{ minute: 21 * 60 + 33, samples: 2 }]);
  assertEquals(binsByDay.get(4), undefined);
  const reads = queries.filter((q) =>
    q.text.includes("select day_of_week, minute_of_day, sample_count")
  );
  assertEquals(reads.length, 1);
  assertEquals(reads[0].values[1], [3, 4]);
  assert(reads[0].text.includes("= any("));
});

Deno.test("a short trip keeps its middle dwell despite the trim", async () => {
  // 120 s trim would discard a 90 s trip entirely; the proportional trim
  // (10% per end) keeps the middle dwell and contributes it.
  const cfg = testConfig({ trimEndsS: 120 });
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  const t0 = 3_000_000;
  const points: TripPoint[] = [];
  for (let i = 0; i <= 4; i++) {
    points.push({ tMs: t0 + i * 5000, ...at(i * 20), speedMps: 10 });
  }
  for (let i = 5; i <= 12; i++) {
    points.push({ tMs: t0 + i * 5000, ...at(100), speedMps: 0 });
  }
  for (let i = 13; i <= 18; i++) {
    points.push({
      tMs: t0 + i * 5000,
      ...at(100 + (i - 12) * 50),
      speedMps: 10,
    });
  }
  runTrip(consumer, 13, "short-trip", points, { consentVersion: 2 }, clock);
  await consumer.flush();

  assert(
    queries.some((q) => q.text.includes("insert into learned_stops")),
    "expected a stop from the short trip",
  );
  assert(
    queries.some((q) => q.text.includes("insert into learning_dwell_bins")),
    "expected a dwell bin from the short trip",
  );
  assert(
    queries.some((q) => q.text.includes("insert into stop_dwell_stats")),
    "expected a dwell stat from the short trip",
  );
});

Deno.test("stationary fixes at 5 s cadence still create a stop and dwell bin", async () => {
  // Production defaults: 20 m / 10 s corridor spacing. A stopped bus at the
  // app's 5 s cadence is downsampled on every fix, but dwells must still be
  // recorded. This failed when downsampling returned before dwell tracking.
  const cfg = { ...defaultLearningConfig(), trimEndsS: 0 };
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  const t0 = 4_000_000;
  const points: TripPoint[] = [];
  for (let i = 0; i <= 4; i++) {
    points.push({ tMs: t0 + i * 10_000, ...at(i * 50), speedMps: 10 });
  }
  // 5 s stationary fixes at the last moving position: dd = 0 and dt = 5 s,
  // so each one is a downsample candidate.
  for (let i = 1; i <= 4; i++) {
    points.push({ tMs: t0 + 40_000 + i * 5000, ...at(200), speedMps: 0 });
  }
  runTrip(
    consumer,
    14,
    "stationary-trip",
    points,
    { consentVersion: 2 },
    clock,
  );
  await consumer.flush();

  assert(
    queries.some((q) => q.text.includes("insert into learned_stops")),
    "expected a learned stop from stationary fixes",
  );
  assert(
    queries.some((q) => q.text.includes("insert into learning_dwell_bins")),
    "expected a dwell bin from stationary fixes",
  );
});

Deno.test("published route covers the boarding and alighting fixes by default", async () => {
  // Default config with no trim override: trip start/end are the boarding
  // ("Estou no onibus") and alighting ("Desci") fixes, so the published
  // polyline must reach them within the 50 m corridor grid cell.
  const cfg = {
    ...defaultLearningConfig(),
    minSampleSpacingM: 0,
    minSampleSpacingS: 0,
  };
  assertEquals(cfg.trimEndsS, 0);
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);

  runTrip(
    consumer,
    15,
    "full-trip",
    path(0, 400, 1_000_000),
    { consentVersion: 2 },
    clock,
  );
  await consumer.flush();

  const inserts = queries.filter((q) =>
    q.text.includes("insert into learned_routes")
  );
  const insert = inserts[inserts.length - 1];
  assert(insert, "expected a learned_routes insert");
  const decoded = decodePolyline(insert.values[3] as string, 5);
  assert(decoded.length >= 2, "expected a published polyline");
  const boarding = at(0);
  const alighting = at(400);
  const startDist = distM(
    decoded[0].lat,
    decoded[0].lng,
    boarding.lat,
    boarding.lng,
  );
  const endDist = distM(
    decoded[decoded.length - 1].lat,
    decoded[decoded.length - 1].lng,
    alighting.lat,
    alighting.lng,
  );
  assert(startDist < 50, `polyline starts ${startDist} m from boarding fix`);
  assert(endDist < 50, `polyline ends ${endDist} m from alighting fix`);
});

Deno.test("an explicit positive trimEndsS still drops the trip ends", async () => {
  // 300 s trip moving 2 m/s east. A 120 s trim keeps only fixes between
  // 120 s and 180 s, i.e. east 240 m to 360 m: neither the boarding fix
  // (east 0) nor the alighting fix (east 600) may reach the polyline.
  const cfg = testConfig({ trimEndsS: 120 });
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  const points: TripPoint[] = [];
  for (let i = 0; i <= 60; i++) {
    points.push({
      tMs: 1_000_000 + i * 5000,
      ...at(i * 10),
      speedMps: 2,
    });
  }
  runTrip(consumer, 16, "trimmed-trip", points, { consentVersion: 2 }, clock);
  await consumer.flush();

  const inserts = queries.filter((q) =>
    q.text.includes("insert into learned_routes")
  );
  const insert = inserts[inserts.length - 1];
  assert(insert, "expected a learned_routes insert");
  const decoded = decodePolyline(insert.values[3] as string, 5);
  const east = decoded.map((p) => eastOf(p.lat, p.lng));
  assert(Math.min(...east) > 200, `polyline starts at ${Math.min(...east)}`);
  assert(Math.max(...east) < 420, `polyline ends at ${Math.max(...east)}`);
  assert(
    Math.max(...east) > 300,
    `trimmed middle missing: ${Math.max(...east)}`,
  );
});

Deno.test("endpoint dwells reach learned stops and dwell bins when trim is 0", async () => {
  // With the default trimEndsS = 0, dwells at the boarding and alighting
  // fixes (the first and last accepted fixes) must contribute stops and
  // dwell bins, not be discarded by an end trim.
  const cfg = testConfig();
  const { sql, queries } = fakeSql();
  const clock = { now: 0 };
  const consumer = consumerFor(cfg, sql, clock);
  const t0 = 5_000_000;
  const points: TripPoint[] = [
    { tMs: t0, ...at(0), speedMps: 0 },
    { tMs: t0 + 5000, ...at(0), speedMps: 0 },
    { tMs: t0 + 10_000, ...at(0), speedMps: 0 },
  ];
  for (let i = 1; i <= 8; i++) {
    points.push({
      tMs: t0 + 10_000 + i * 5000,
      ...at(i * 50),
      speedMps: 10,
    });
  }
  points.push(
    { tMs: t0 + 55_000, ...at(400), speedMps: 0 },
    { tMs: t0 + 60_000, ...at(400), speedMps: 0 },
  );
  runTrip(consumer, 17, "end-dwell-trip", points, { consentVersion: 2 }, clock);
  await consumer.flush();

  const stopInserts = queries.filter((q) =>
    q.text.includes("insert into learned_stops")
  );
  assertEquals(stopInserts.length, 2);
  // One stop at the boarding fix and one at the alighting fix.
  const easts = stopInserts.map((q) =>
    eastOf(q.values[4] as number, q.values[5] as number)
  ).sort((a, b) => a - b);
  assert(easts[0] < 30, `boarding stop at east ${easts[0]}`);
  assert(easts[1] > 370, `alighting stop at east ${easts[1]}`);
  assertEquals(
    queries.filter((q) => q.text.includes("insert into learning_dwell_bins"))
      .length,
    2,
  );
  assertEquals(
    queries.filter((q) => q.text.includes("insert into stop_dwell_stats"))
      .length,
    2,
  );
});

const TEST_DB = Deno.env.get("TEST_DATABASE_URL");

Deno.test({
  name: "learnedRouteForLine picks the direction with more sample trips",
  ignore: !TEST_DB,
  fn: async () => {
    const sql = openDb(TEST_DB!);
    const lineId = 990_001;
    try {
      await sql`delete from learned_routes where line_id = ${lineId}`;
      const polyline = "_p~iF~ps|U_ulLnnqC";
      await sql`
        insert into learned_routes
          (line_id, direction, version, status, polyline, point_count,
           sample_trips, computed_at)
        values
          (${lineId}, 0, 1, 'active', ${polyline}, 2, 3, now()),
          (${lineId}, 1, 1, 'active', ${polyline}, 2, 7, now())
      `;
      const consumer = consumerFor(defaultLearningConfig(), sql);
      const route = await consumer.learnedRouteForLine(lineId);
      assertEquals(route?.dir, 1);
      assertEquals(route?.trips, 7);
    } finally {
      await sql`delete from learned_routes where line_id = ${lineId}`;
      await sql.end();
    }
  },
});

Deno.test({
  name: "one moving trip persists corridor rows and publishes a route",
  ignore: !TEST_DB,
  fn: async () => {
    const sql = openDb(TEST_DB!);
    const lineId = 990_002;
    const cleanUp = async () => {
      await sql`delete from learned_routes where line_id = ${lineId}`;
      await sql`delete from learning_route_cells where line_id = ${lineId}`;
      await sql`delete from learning_route_edges where line_id = ${lineId}`;
      await sql`delete from learning_route_state where line_id = ${lineId}`;
    };
    try {
      await cleanUp();
      const clock = { now: 0 };
      const consumer = consumerFor(testConfig({ trimEndsS: 0 }), sql, clock);
      runTrip(
        consumer,
        lineId,
        "db-corridor-trip",
        path(0, 400, 5_000_000),
        { consentVersion: 2 },
        clock,
      );
      await consumer.flush();

      const cells = await sql`
        select count(*)::int as n from learning_route_cells
        where line_id = ${lineId}
      ` as unknown as Array<{ n: number }>;
      assert(cells[0].n > 0, `route cells were ${cells[0].n}`);

      const edges = await sql`
        select count(*)::int as n from learning_route_edges
        where line_id = ${lineId}
      ` as unknown as Array<{ n: number }>;
      assert(edges[0].n > 0, `route edges were ${edges[0].n}`);

      const state = await sql`
        select sample_trips from learning_route_state
        where line_id = ${lineId}
      ` as unknown as Array<{ sample_trips: number }>;
      assertEquals(state.length, 1);
      assertEquals(state[0].sample_trips, 1);

      const routes = await sql`
        select status, sample_trips from learned_routes
        where line_id = ${lineId} and status = 'active'
      ` as unknown as Array<{ status: string; sample_trips: number }>;
      assertEquals(routes.length, 1);
      assertEquals(routes[0].sample_trips, 1);
    } finally {
      await cleanUp();
      await sql.end();
    }
  },
});

Deno.test({
  name: "a DB trip records one passage minute and reads it back",
  ignore: !TEST_DB,
  fn: async () => {
    const sql = openDb(TEST_DB!);
    const lineId = 990_003;
    const cleanUp = async () => {
      await sql`delete from learned_routes where line_id = ${lineId}`;
      await sql`delete from learning_route_cells where line_id = ${lineId}`;
      await sql`delete from learning_route_edges where line_id = ${lineId}`;
      await sql`delete from learning_route_state where line_id = ${lineId}`;
      // Passage, dwell and segment rows cascade from the stop.
      await sql`delete from learned_stops where line_id = ${lineId}`;
    };
    try {
      await cleanUp();
      const clock = { now: 0 };
      const consumer = consumerFor(testConfig(), sql, clock);
      singleDwellTrip(consumer, lineId, clock);
      await consumer.flush();

      const rows = await sql`
        select p.stop_id, p.day_of_week, p.minute_of_day, p.sample_count
        from learning_passage_bins p
        join learned_stops s on s.id = p.stop_id
        where s.line_id = ${lineId}
      ` as unknown as Array<{
        stop_id: string;
        day_of_week: number;
        minute_of_day: number;
        sample_count: number;
      }>;
      assertEquals(rows.length, 1);
      // 2_000_000 ms is 1969-12-31 21:33:20 in Sao Paulo.
      assertEquals(rows[0].day_of_week, 3);
      assertEquals(rows[0].minute_of_day, 21 * 60 + 33);
      assertEquals(rows[0].sample_count, 1);
      assertEquals(
        (await consumer.passageBins(rows[0].stop_id, [3, 4])).get(3),
        [{ minute: 21 * 60 + 33, samples: 1 }],
      );
      // One query serves both weekdays in ascending day, then minute order,
      // regardless of the order the caller passed the days in.
      await sql`
        insert into learning_passage_bins
          (line_id, direction, stop_id, day_of_week, minute_of_day, sample_count)
        values (${lineId}, 0, ${rows[0].stop_id}, 4, 120, 3)
      `;
      assertEquals(
        await consumer.passageBins(rows[0].stop_id, [4, 3]),
        new Map([
          [3, [{ minute: 21 * 60 + 33, samples: 1 }]],
          [4, [{ minute: 120, samples: 3 }]],
        ]),
      );
    } finally {
      await cleanUp();
      await sql.end();
    }
  },
});
