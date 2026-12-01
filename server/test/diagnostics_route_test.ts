import { assert, assertEquals } from "@std/assert";
import { Hono } from "@hono/hono";
import type { Sql } from "../src/db/client.ts";
import { defaultRuntimeConfig } from "../src/config/runtime.ts";
import { buildDiagnosticsRoutes } from "../src/http/diagRoutes.ts";

type Vars = {
  Variables: { requestId: string; deviceId: string; clientIp: string };
};

type InsertDiagnostic = (
  sql: Sql,
  deviceId: string | null,
  payload: unknown,
) => Promise<void>;

const requestId = "diagnostics-request";
const body = {
  v: 1,
  app: "pontual",
  build: "0.1.0",
  platform: "web",
  os: "web",
  records: [{ l: "e", m: "sensitive diagnostic record" }],
  crash: "sensitive crash detail",
  optIn: true,
};

function testApp(serviceEnabled: boolean, insertDiagnostic: InsertDiagnostic) {
  const app = new Hono<Vars>();
  app.use("*", async (c, next) => {
    c.set("requestId", requestId);
    c.set("deviceId", "test-device");
    c.set("clientIp", "127.0.0.1");
    await next();
  });
  app.route(
    "/",
    buildDiagnosticsRoutes({
      sql: {} as Sql,
      runtime: () =>
        Promise.resolve({ ...defaultRuntimeConfig(), serviceEnabled }),
      insertDiagnostic,
    }),
  );
  return app;
}

async function post(app: Hono<Vars>): Promise<Response> {
  return await app.request("/v1/diagnostics", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });
}

Deno.test("diagnostics insert failure returns 500 and logs only request id", async () => {
  const logs: string[] = [];
  const originalLog = console.log;
  console.log = (...args: unknown[]) => {
    logs.push(args.join(" "));
  };
  try {
    const app = testApp(true, () => Promise.reject(new Error("insert failed")));
    const res = await post(app);
    assertEquals(res.status, 500);
    assertEquals(await res.json(), { e: "internal" });
  } finally {
    console.log = originalLog;
  }

  assertEquals(logs.length, 1);
  assertEquals(JSON.parse(logs[0]), {
    level: "error",
    msg: "diagnostics insert failed",
    requestId,
  });
});

Deno.test("diagnostics route honors the service kill switch", async () => {
  let inserts = 0;
  const app = testApp(false, () => {
    inserts += 1;
    return Promise.resolve();
  });
  const res = await post(app);
  assertEquals(res.status, 503);
  assertEquals(res.headers.get("Retry-After"), "30");
  assertEquals(await res.json(), { e: "maint" });
  assertEquals(inserts, 0);
});

Deno.test("diagnostics insert success returns 204", async () => {
  let inserted: unknown;
  const app = testApp(true, (_sql, deviceId, payload) => {
    inserted = { deviceId, payload };
    return Promise.resolve();
  });
  const res = await post(app);
  assertEquals(res.status, 204);
  assertEquals(await res.text(), "");
  assert(inserted !== undefined);
  assertEquals(inserted, { deviceId: null, payload: body });
});
