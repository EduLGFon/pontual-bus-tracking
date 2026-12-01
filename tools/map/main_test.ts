// Coverage checks for the offline map extract bbox.
import { assert, assertEquals, assertRejects } from "@std/assert";
import {
  buildCandidates,
  checkCoverage,
  extractCommand,
  geometryCoords,
  isBuildDate,
  loadBbox,
  missingBinHelp,
  resolveBuildDate,
} from "./main.ts";

Deno.test("extract bbox covers municipality and app bounds", async () => {
  const bbox = await loadBbox();
  const c = await checkCoverage(bbox);
  assert(c.municipalityInsideExtract, c.notes.join("; "));
  assert(c.appBoundsInsideExtract, c.notes.join("; "));
  assert(c.routesInsideExtract, c.notes.join("; "));
});

Deno.test("geometryCoords reads features and collections", () => {
  assertEquals(
    geometryCoords({
      type: "LineString",
      coordinates: [[-40, -19], [-39.6, -18.5]],
    }),
    [[-40, -19], [-39.6, -18.5]],
  );
  assertEquals(
    geometryCoords({
      type: "FeatureCollection",
      features: [{
        type: "Feature",
        geometry: { type: "Point", coordinates: [-40, -19] },
      }],
    }),
    [[-40, -19]],
  );
  assertEquals(geometryCoords({ type: "Empty" }), []);
});

Deno.test("extract command uses bbox order lon,lat and the given build", async () => {
  const bbox = await loadBbox();
  const cmd = extractCommand(bbox, "out.pmtiles", "20261201");
  assertEquals(cmd.slice(0, 3), [
    "pmtiles",
    "extract",
    "https://build.protomaps.com/20261201.pmtiles",
  ]);
  assert(cmd.some((a) => a.startsWith("--bbox=-40.46,-19.2,-39.5,-18.39")));
  const capped = extractCommand(bbox, "out.pmtiles", "20261201", 14);
  assert(capped.includes("--maxzoom=14"));
});

Deno.test("buildCandidates walks back from today in UTC", () => {
  const dates = buildCandidates(new Date("2026-12-01T23:30:00Z"), 3);
  assertEquals(dates, ["20261201", "20261130", "20261129"]);
});

Deno.test("isBuildDate accepts real dates only", () => {
  assert(isBuildDate("20261201"));
  assertEquals(isBuildDate("20260230"), false);
  assertEquals(isBuildDate("2026-12-01"), false);
  assertEquals(isBuildDate("latest"), false);
});

function fakeFetch(answer: (url: string) => number): typeof fetch {
  return ((input: string | URL | Request) => {
    const url = String(input instanceof Request ? input.url : input);
    return Promise.resolve(new Response(null, { status: answer(url) }));
  }) as typeof fetch;
}

Deno.test("resolveBuildDate picks the newest published build", async () => {
  const bbox = { ...(await loadBbox()), protomaps_build: "latest" };
  const seen: string[] = [];
  const fetchImpl = fakeFetch((url) => {
    seen.push(url);
    return url.includes("20261201") ? 404 : 200;
  });

  const build = await resolveBuildDate(bbox, {
    now: new Date("2026-12-01T12:00:00Z"),
    fetchImpl,
  });

  assertEquals(build, "20261130");
  assertEquals(seen.length, 2);
  assert(seen.every((u) => u.startsWith("https://build.protomaps.com/")));
});

Deno.test("resolveBuildDate honors an explicit pin without probing", async () => {
  const bbox = await loadBbox();
  let probes = 0;
  const fetchImpl = fakeFetch(() => {
    probes++;
    return 200;
  });

  const build = await resolveBuildDate(bbox, {
    pin: "20261117",
    fetchImpl,
  });

  assertEquals(build, "20261117");
  assertEquals(probes, 0);
});

Deno.test("resolveBuildDate rejects a malformed pin", async () => {
  const bbox = { ...(await loadBbox()), protomaps_build: "latest" };
  await assertRejects(
    () => resolveBuildDate(bbox, { pin: "2026-12-01" }),
    Error,
    "invalid Protomaps build date",
  );
});

Deno.test("missing binary help names the binary and the manual command", () => {
  const help = missingBinHelp("pmtiles", "1.31.2", [
    "pmtiles",
    "verify",
    "f.pmtiles",
  ]);
  assert(help.includes('tried "pmtiles"'));
  assert(help.includes("1.31.2"));
  assert(help.includes("PMTILES_BIN"));
  assert(help.includes("pmtiles verify f.pmtiles"));
});
