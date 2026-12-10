// Data tool tests: schema-driven structure plus semantic rules.
import { assert, assertEquals, assertRejects, assertThrows } from "@std/assert";
import {
  buildBundle,
  BundleFs,
  checkSemantics,
  checkStopsSemantics,
  checkStructure,
  readLineFiles,
} from "./main.ts";

/** In-memory build filesystem: no write or env permission needed in tests. */
function memoryFs(
  routes: Record<string, string> = {},
): BundleFs & { written: Map<string, string> } {
  const written = new Map<string, string>();
  return {
    written,
    mkdir: () => Promise.resolve(),
    writeTextFile: (path, data) => {
      written.set(String(path), data);
      return Promise.resolve();
    },
    readDir: (path) => {
      const dir = String(path).replace(/\/$/, "");
      return (async function* () {
        for (const name of Object.keys(routes)) {
          yield {
            name,
            path: `${dir}/${name}`,
            isFile: true,
            isDirectory: false,
            isSymlink: false,
          };
        }
      })();
    },
    readTextFile: (path) =>
      Promise.resolve(routes[String(path).split("/").pop() ?? ""] ?? ""),
  };
}

function writtenText(fs: { written: Map<string, string> }, suffix: string) {
  const entry = [...fs.written].find(([path]) => path.endsWith(suffix));
  if (!entry) throw new Error(`no written file ending with ${suffix}`);
  return entry[1];
}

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
  const fs = memoryFs();
  await buildBundle(files, [], undefined, fs, "https://api.localhost");
  const headers = writtenText(fs, "_headers");
  assert(headers.includes("/data/manifest.json"));
  assert(headers.includes("/data/config.json"));
  assert(headers.includes("no-cache"));
  assert(headers.includes("Content-Security-Policy"));
});

Deno.test("bundle writes return slot alongside go", async () => {
  const files = await readLineFiles();
  checkSemantics(files);
  const code = String(files[0].data.code);
  const fs = memoryFs({
    [`${code}.geojson`]: JSON.stringify({
      type: "LineString",
      coordinates: [[-39.85, -18.72], [-39.84, -18.71]],
    }),
    [`${code}-return.geojson`]: JSON.stringify({
      type: "LineString",
      coordinates: [[-39.84, -18.71], [-39.85, -18.72]],
    }),
  });
  const manifest = await buildBundle(
    files,
    [],
    new URL("memory:///routes/"),
    fs,
    "https://api.localhost",
  ) as { routes: Record<string, string> };
  const goPath = manifest.routes[code];
  const retPath = manifest.routes[`${code}-return`];
  assert(goPath);
  assert(retPath);
  assert(goPath !== retPath);
  const goFile = JSON.parse(writtenText(fs, goPath));
  const retFile = JSON.parse(writtenText(fs, retPath));
  assert(goFile.polyline !== retFile.polyline);
});

Deno.test("bundle rejects return slot without go counterpart", async () => {
  const files = await readLineFiles();
  checkSemantics(files);
  const code = String(files[0].data.code);
  const fs = memoryFs({
    [`${code}-return.geojson`]: JSON.stringify({
      type: "LineString",
      coordinates: [[-39.84, -18.71], [-39.85, -18.72]],
    }),
  });
  await assertRejects(
    () =>
      buildBundle(
        files,
        [],
        new URL("memory:///routes/"),
        fs,
        "https://api.localhost",
      ),
    Error,
    "no go counterpart",
  );
});

Deno.test("bundle rejects same-polyline routes in go-first order", async () => {
  const files = await readLineFiles();
  checkSemantics(files);
  const code = String(files[0].data.code);
  const same = JSON.stringify({
    type: "LineString",
    coordinates: [[-39.85, -18.72], [-39.84, -18.71]],
  });
  const fs = memoryFs({
    [`${code}.geojson`]: same,
    [`${code}-return.geojson`]: same,
  });
  await assertRejects(
    () =>
      buildBundle(
        files,
        [],
        new URL("memory:///routes/"),
        fs,
        "https://api.localhost",
      ),
    Error,
    "direction-separated",
  );
});

Deno.test("bundle rejects same-polyline routes in return-first order", async () => {
  const files = await readLineFiles();
  checkSemantics(files);
  const code = String(files[0].data.code);
  const same = JSON.stringify({
    type: "LineString",
    coordinates: [[-39.85, -18.72], [-39.84, -18.71]],
  });
  const fs = memoryFs({
    [`${code}-return.geojson`]: same,
    [`${code}.geojson`]: same,
  });
  await assertRejects(
    () =>
      buildBundle(
        files,
        [],
        new URL("memory:///routes/"),
        fs,
        "https://api.localhost",
      ),
    Error,
    "direction-separated",
  );
});

Deno.test("bundle data_version changes when route payload changes", async () => {
  const files = await readLineFiles();
  checkSemantics(files);
  const code = String(files[0].data.code);
  const mk = (dx: number) =>
    memoryFs({
      [`${code}.geojson`]: JSON.stringify({
        type: "LineString",
        coordinates: [[-39.85, -18.72], [-39.85 + dx, -18.71]],
      }),
      [`${code}-return.geojson`]: JSON.stringify({
        type: "LineString",
        coordinates: [[-39.85 + dx, -18.71], [-39.85, -18.72]],
      }),
    });
  const m1 = await buildBundle(
    files,
    [],
    new URL("memory:///routes/"),
    mk(0.01),
    "https://api.localhost",
  ) as { data_version: string };
  const m2 = await buildBundle(
    files,
    [],
    new URL("memory:///routes/"),
    mk(0.02),
    "https://api.localhost",
  ) as { data_version: string };
  assert(m1.data_version !== m2.data_version);
});
