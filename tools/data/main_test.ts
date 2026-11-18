// Data tool tests: schema-driven structure plus semantic rules.
import { assert, assertEquals, assertRejects, assertThrows } from "@std/assert";
import {
  buildBundle,
  checkSemantics,
  checkStopsSemantics,
  checkStructure,
  readLineFiles,
} from "./main.ts";

const SCHEMA = {
  required: ["schema", "id", "code"],
  additionalProperties: false,
  properties: {
    schema: { type: "integer", const: 1 },
    id: { type: "integer", minimum: 1 },
    code: { type: "string", pattern: "^[a-z0-9-]{2,40}$" },
  },
};

Deno.test("structure rejects missing and unknown keys", () => {
  assertThrows(
    () => checkStructure("x.json", SCHEMA, { schema: 1, id: 1 }),
    Error,
    "missing",
  );
  assertThrows(
    () =>
      checkStructure("x.json", SCHEMA, {
        schema: 1,
        id: 1,
        code: "a1",
        bogus: 2,
      }),
    Error,
    "unknown key",
  );
  checkStructure("x.json", SCHEMA, { schema: 1, id: 1, code: "a1" });
});

Deno.test("semantics rejects duplicates and unsorted times", () => {
  const line = (id: number, code: string, times: string[]) => ({
    path: `${code}.json`,
    bytes: 10,
    data: {
      id,
      code,
      short: code.slice(0, 2),
      schedules: [{ day_type: "weekday", origin: "A", times }],
    },
  });
  assertThrows(
    () => checkSemantics([line(1, "a1", ["05:30"]), line(1, "a2", ["05:30"])]),
    Error,
    "duplicate id",
  );
  assertThrows(
    () => checkSemantics([line(1, "a1", ["06:10", "05:30"])]),
    Error,
    "unsorted",
  );
  assertThrows(
    () => checkSemantics([line(1, "a1", ["25:00"])]),
    Error,
    "bad time",
  );
  checkSemantics([line(1, "a1", ["05:30", "06:10"])]);
  assertEquals(typeof checkSemantics, "function");
  assert(true);
});

Deno.test("every active line is live-capable", async () => {
  const files = await readLineFiles();
  for (const file of files) {
    if (file.data.is_active === true) {
      assertEquals(
        file.data.pilot,
        true,
        `${file.path}: active line must have pilot true`,
      );
    } else {
      assertEquals(
        file.data.pilot,
        false,
        `${file.path}: inactive line must stay timetable-only`,
      );
    }
  }
});

Deno.test("stops semantics: unique sorted ids inside the area", () => {
  const stop = (id: string, lat = -18.72, lng = -39.85) => ({
    id,
    name: null,
    lat,
    lng,
    src: "osm",
  });
  assertThrows(
    () => checkStopsSemantics([stop("s1"), stop("s1")]),
    Error,
    "duplicate id",
  );
  assertThrows(
    () => checkStopsSemantics([stop("s2"), stop("s1")]),
    Error,
    "sorted",
  );
  assertThrows(
    () => checkStopsSemantics([stop("s1", -18.0, -39.85)]),
    Error,
    "outside",
  );
  checkStopsSemantics([stop("s1"), stop("s2")]);
});

Deno.test("bundle writes headers with revalidation rules", async () => {
  const files = await readLineFiles();
  checkSemantics(files);
  await buildBundle(files);
  const headers = await Deno.readTextFile(
    new URL("../../build/_headers", import.meta.url),
  );
  assert(headers.includes("/data/manifest.json"));
  assert(headers.includes("/data/config.json"));
  assert(headers.includes("no-cache"));
  assert(headers.includes("Content-Security-Policy"));
});

Deno.test("bundle writes return slot alongside go", async () => {
  const files = await readLineFiles();
  checkSemantics(files);
  const code = String(files[0].data.code);
  const buildUrl = new URL("../../build/", import.meta.url);
  await Deno.mkdir(buildUrl, { recursive: true });
  const tmp = await Deno.makeTempDir({ dir: buildUrl.pathname });
  const routesDir = new URL("routes/", `file://${tmp}/`);
  await Deno.mkdir(routesDir, { recursive: true });
  await Deno.writeTextFile(
    new URL(`${code}.geojson`, routesDir),
    JSON.stringify({
      type: "LineString",
      coordinates: [[-39.85, -18.72], [-39.84, -18.71]],
    }),
  );
  await Deno.writeTextFile(
    new URL(`${code}-return.geojson`, routesDir),
    JSON.stringify({
      type: "LineString",
      coordinates: [[-39.84, -18.71], [-39.85, -18.72]],
    }),
  );
  try {
    const manifest = await buildBundle(files, [], routesDir) as {
      routes: Record<string, { polyline?: string } | string>;
    };
    const goPath = manifest.routes[code] as string;
    const retPath = manifest.routes[`${code}-return`] as string;
    assert(goPath);
    assert(retPath);
    assert(goPath !== retPath);
    const goFile = JSON.parse(
      await Deno.readTextFile(new URL(goPath, buildUrl)),
    );
    const retFile = JSON.parse(
      await Deno.readTextFile(new URL(retPath, buildUrl)),
    );
    assert(goFile.polyline !== retFile.polyline);
  } finally {
    await Deno.remove(tmp, { recursive: true }).catch(() => {});
  }
});

Deno.test("bundle rejects return slot without go counterpart", async () => {
  const files = await readLineFiles();
  checkSemantics(files);
  const code = String(files[0].data.code);
  const buildUrl = new URL("../../build/", import.meta.url);
  await Deno.mkdir(buildUrl, { recursive: true });
  const tmp = await Deno.makeTempDir({ dir: buildUrl.pathname });
  const routesDir = new URL("routes/", `file://${tmp}/`);
  await Deno.mkdir(routesDir, { recursive: true });
  await Deno.writeTextFile(
    new URL(`${code}-return.geojson`, routesDir),
    JSON.stringify({
      type: "LineString",
      coordinates: [[-39.84, -18.71], [-39.85, -18.72]],
    }),
  );
  try {
    await assertRejects(
      () => buildBundle(files, [], routesDir),
      Error,
      "no go counterpart",
    );
  } finally {
    await Deno.remove(tmp, { recursive: true }).catch(() => {});
  }
});
