// T12 read endpoint tests: AC05 (read side) and AC06 (HTTP part).
// Vehicles snapshot with ETag, live lines, unknown lines, IP rate limits.
// A tiny in-memory SQL fake keeps these HTTP tests self-contained; the
// repositories still receive typed rows through the same tagged template.
import { assert, assertEquals } from "@std/assert";
import { registryResolver } from "../src/data/lines.ts";
import type { Sql } from "../src/db/client.ts";
import { recordPassage } from "../src/domain/arrivals.ts";
import { applyPing, startTrip } from "../src/domain/ping.ts";
import {
  defaultEngineConfig,
  type EngineEvent,
  type Fix,
} from "../src/domain/types.ts";
import { buildApp } from "../src/http/app.ts";
import { createStore } from "../src/state/store.ts";
import { Hub } from "../src/ws/hub.ts";

const cfg = defaultEngineConfig();
const BUS = { lat: -18.72, lng: -39.85 };

function fix(over: Partial<Fix> = {}): Fix {
  return {
    lat: BUS.lat,
    lng: BUS.lng,
    speedMps: 8,
    heading: 90,
    accuracyM: 10,
    batteryPct: 80,
    charging: false,
    seq: 1,
    role: "W",
    ...over,
  };
}

/**
 * Minimal Sql stand-in for the device/consent/config queries these tests
 * exercise. Unknown queries return no rows rather than reaching a database.
 */
function fakeSql(): Sql {
  const devices = new Map<
    string,
    { hash: Uint8Array; expiresAt: Date }
  >();
  const consents = new Map<string, number>();
  let nextId = 0;

  const query = (
    strings: TemplateStringsArray,
    ...values: unknown[]
  ): Promise<unknown[]> => {
    const text = strings.join(" ").replace(/\s+/g, " ").toLowerCase();
    if (text.includes("insert into devices")) {
      const id = `00000000-0000-4000-8000-${
        String(nextId++).padStart(12, "0")
      }`;
      const hash = values[0] as Uint8Array;
      const expiresAt = values[1] as Date;
      devices.set(id, { hash, expiresAt });
      return Promise.resolve([{
        id,
        tokenHash: hash,
        createdAt: new Date(),
        lastSeenAt: new Date(),
        expiresAt,
      }]);
    }
    if (text.includes("from devices where token_hash")) {
      const hash = values[0] as Uint8Array;
      for (const [id, row] of devices) {
        if (
          row.hash.length === hash.length &&
          row.hash.every((b, i) => b === hash[i])
        ) {
          return Promise.resolve([{
            id,
            tokenHash: row.hash,
            createdAt: new Date(),
            lastSeenAt: new Date(),
            expiresAt: row.expiresAt,
          }]);
        }
      }
      return Promise.resolve([]);
    }
    if (text.includes("insert into consents")) {
      const id = values[0] as string;
      consents.set(id, Math.max(consents.get(id) ?? 0, values[1] as number));
      return Promise.resolve([]);
    }
    if (text.includes("select version from consents")) {
      const version = consents.get(values[0] as string);
      return Promise.resolve(version === undefined ? [] : [{ version }]);
    }
    if (text.includes("as blocked")) {
      return Promise.resolve([{
        blocked: false,
        consent: consents.get(values[0] as string) ?? null,
      }]);
    }
    if (text.includes("select learning_opt_out")) {
      return Promise.resolve([{ optOut: false }]);
    }
    // Runtime config falls back to defaults when app_config is empty.
    return Promise.resolve([]);
  };
  return query as unknown as Sql;
}

function app() {
  const store = createStore();
  const hono = buildApp({
    sql: fakeSql(),
    store,
    lines: registryResolver([{ id: 7, isActive: true, route: null }]),
    hub: new Hub(),
    followerJitterS: 0,
    onLineChanged: () => {},
    reportsEnabled: () => false,
    trustCloudflare: false,
    allowedOrigins: [],
    engine: defaultEngineConfig(),
  });
  return { hono, store };
}

/** Seed one moving vehicle on line 7 at fake time base. */
function seedVehicle(
  store: ReturnType<typeof createStore>,
  base: number,
): void {
  const events: EngineEvent[] = [];
  startTrip(
    store,
    events,
    "d1",
    { id: 7, isActive: true },
    fix({ seq: 0 }),
    base,
    cfg,
  );
  applyPing(store, events, "d1", null, fix({ seq: 1 }), base + 5000, cfg, 0);
  applyPing(
    store,
    events,
    "d1",
    null,
    fix({ seq: 2, lat: BUS.lat + 0.0001 }),
    base + 10000,
    cfg,
    0,
  );
}

Deno.test("vehicles snapshot shape, ETag, and cache headers", async () => {
  const { hono, store } = app();
  seedVehicle(store, Date.now() - 10000);
  const res = await hono.request("/v1/lines/7/vehicles");
  assertEquals(res.status, 200);
  assertEquals(res.headers.get("cache-control"), "public, max-age=5");
  const etag = res.headers.get("etag");
  assert(etag && etag.length > 0);
  const body = await res.json() as { t: number; v: number[][] };
  assert(typeof body.t === "number" && Array.isArray(body.v));
  assertEquals(body.v.length, 1);
  // Field 8 is the additive trust level; the first 7 fields are unchanged.
  assertEquals(body.v[0].length, 9);
  assertEquals(body.v[0][5], 1);
  assertEquals(body.v[0][8], 1);
  for (const field of [0, 1, 2, 4, 5, 6, 7, 8]) {
    assert(typeof body.v[0][field] === "number", `field ${field}`);
  }

  const cached = await hono.request("/v1/lines/7/vehicles", {
    headers: { "if-none-match": etag },
  });
  assertEquals(cached.status, 304);
});

Deno.test("unknown or inactive lines are 404", async () => {
  const { hono } = app();
  assertEquals((await hono.request("/v1/lines/999/vehicles")).status, 404);
  assertEquals((await hono.request("/v1/lines/abc/vehicles")).status, 404);
});

Deno.test("live lists only lines with vehicles", async () => {
  const { hono, store } = app();
  const empty = await hono.request("/v1/live");
  assertEquals(empty.status, 200);
  assertEquals(await empty.json(), []);
  assertEquals(empty.headers.get("cache-control"), "public, max-age=10");

  seedVehicle(store, Date.now() - 10000);
  const live = await hono.request("/v1/live");
  assertEquals(await live.json(), [[7, 1]]);
});

Deno.test("D30 arrivals carry timestamps only, 404 on unknown line", async () => {
  const { hono, store } = app();
  assertEquals((await hono.request("/v1/lines/999/arrivals")).status, 404);
  const empty = await hono.request("/v1/lines/7/arrivals");
  assertEquals(empty.status, 200);
  assertEquals(
    empty.headers.get("cache-control"),
    "public, max-age=10",
  );
  const none = await empty.json() as {
    t: number;
    line: number;
    passages: number[];
    headwayMin: number | null;
    headwayP90Min: number | null;
    sampleSize: number;
  };
  assertEquals(none.sampleSize, 0);
  assertEquals(none.passages, []);
  assertEquals(none.headwayMin, null);
  assertEquals(none.headwayP90Min, null);

  seedVehicle(store, Date.now() - 10000);
  const res = await hono.request("/v1/lines/7/arrivals");
  assertEquals(res.status, 200);
  const body = await res.json() as typeof none;
  assertEquals(body.line, 7);
  assertEquals(body.sampleSize, 1);
  assertEquals(body.passages.length, 1);
  assertEquals(body.headwayP90Min, null);
  const text = JSON.stringify(body);
  assert(!text.includes("device"));
  assert(!text.includes("lat") && !text.includes("lng"));

  // Three ascending sightings expose p90; earlier fields stay unchanged.
  const now = Date.now();
  store.passages.delete(7);
  recordPassage(store, 7, now - 25 * 60000);
  recordPassage(store, 7, now - 5 * 60000);
  recordPassage(store, 7, now);
  const three = await (await hono.request("/v1/lines/7/arrivals"))
    .json() as typeof none;
  assertEquals(three.sampleSize, 3);
  assertEquals(three.passages.length, 3);
  assertEquals(three.headwayMin, 12.5);
  assertEquals(three.headwayP90Min, 20);
});

Deno.test("AC08: snapshot IP flood is rate limited", async () => {
  const { hono } = app();
  let last = 200;
  for (let i = 0; i < 125; i++) {
    const r = await hono.request("/v1/live");
    last = r.status;
  }
  assertEquals(last, 429);
});

Deno.test("AC08: device ping flood is contained", async () => {
  const { hono } = app();
  const reg = await hono.request("/v1/devices", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: "{}",
  });
  const { token } = await reg.json() as { token: string };
  await hono.request("/v1/consents", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: `Bearer ${token}`,
    },
    body: '{"version":2}',
  });
  await hono.request("/v1/trip", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: `Bearer ${token}`,
    },
    body: JSON.stringify({
      line: 7,
      lat: -18.72,
      lng: -39.85,
      acc: 10,
      bat: 80,
      chg: false,
    }),
  });
  // Rapid identical pings: duplicates return the current instruction.
  for (let i = 0; i < 4; i++) {
    await hono.request("/v1/trip/ping", {
      method: "POST",
      headers: {
        "content-type": "application/json",
        authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({
        seq: 1,
        lat: -18.72,
        lng: -39.85,
        spd: 8,
        hdg: 90,
        acc: 10,
        bat: 80,
        chg: false,
        role: "W",
      }),
    });
  }
  // Fresh sequence numbers in a burst are ignored without strikes
  // (D29): a fast client stream must not end the trip. Ended trips
  // answer 404 gone, so every 200 here proves survival.
  for (let i = 2; i <= 8; i++) {
    const r = await hono.request("/v1/trip/ping", {
      method: "POST",
      headers: {
        "content-type": "application/json",
        authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({
        seq: i,
        lat: -18.72,
        lng: -39.85,
        spd: 8,
        hdg: 90,
        acc: 10,
        bat: 80,
        chg: false,
        role: "W",
      }),
    });
    assertEquals(r.status, 200);
    const body = JSON.stringify(await r.json());
    assert(!body.includes('"e"'), body);
  }
});
