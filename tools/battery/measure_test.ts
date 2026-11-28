import { assert, assertEquals, assertThrows } from "@std/assert";
import {
  formatReport,
  main,
  parseArgs,
  parseBatterystats,
  parseDurationMs,
} from "./measure.ts";

const FIXTURE_URL = new URL(
  "./fixtures/batterystats-charged.txt",
  import.meta.url,
);

async function loadFixture(): Promise<string> {
  return await Deno.readTextFile(FIXTURE_URL);
}

Deno.test("parseDurationMs handles h/m/s/ms", () => {
  assertEquals(parseDurationMs("1h 30m 0s 000ms"), 5_400_000);
  assertEquals(parseDurationMs("2m 10s 300ms"), 130_300);
  assertEquals(parseDurationMs("45s 100ms"), 45_100);
  assertEquals(parseDurationMs("500ms"), 500);
  assertEquals(parseDurationMs("garbage"), null);
});

Deno.test("parseArgs parses flags and rejects unknown", () => {
  const parsed = parseArgs([
    "--file",
    "x.txt",
    "--package",
    "com.example.app",
    "--json",
  ]);
  assertEquals(parsed.file, "x.txt");
  assertEquals(parsed.packageName, "com.example.app");
  assertEquals(parsed.json, true);
  assertThrows(() => parseArgs(["--file"]), Error, "--file requires");
  assertThrows(() => parseArgs(["--wat"]), Error, "unknown argument");
});

Deno.test("parseBatterystats extracts package report from fixture", async () => {
  const text = await loadFixture();
  const report = parseBatterystats(text, {
    packageName: "com.spotnik.pontual",
  });
  assertEquals(report.package, "com.spotnik.pontual");
  assertEquals(report.estimatedMah, 45.6);
  assertEquals(report.dischargePercent, 4.0);
  assertEquals(report.durationMs, 5_400_000);
  assert(report.mahPerHour !== null);
  assertEquals(Math.round(report.mahPerHour * 10) / 10, 30.4);
  assert(report.topWakelocks.length >= 1);
  assert(
    report.topWakelocks[0].name.includes("LocationService"),
    "top wakelock should include LocationService",
  );
  assertEquals(report.topWakelocks[0].durationMs, 5_100_000);
  assert(report.topServices.length >= 1);
  const names = report.topServices.map((s) => s.name);
  assert(names.includes("com.spotnik.pontual.LocationService"));
  assertEquals(report.warnings.length, 0);
});

Deno.test("formatReport includes key fields", async () => {
  const report = parseBatterystats(await loadFixture(), {
    packageName: "com.spotnik.pontual",
  });
  const out = formatReport(report);
  assert(out.includes("com.spotnik.pontual"));
  assert(out.includes("45.60 mAh"));
  assert(out.includes("4.00 %"));
  assert(out.includes("1h 30m 0s"));
  assert(out.includes("30.40 mAh/h"));
  assert(out.includes("LocationService"));
});

Deno.test("parseBatterystats rejects empty input", () => {
  assertThrows(
    () => parseBatterystats("", { packageName: "com.spotnik.pontual" }),
    Error,
    "empty",
  );
});

Deno.test("parseBatterystats attributes mAh to the correct uid in multi-uid dump", async () => {
  const text = await Deno.readTextFile(
    new URL("./fixtures/batterystats-multiuid.txt", import.meta.url),
  );
  const report = parseBatterystats(text, {
    packageName: "com.spotnik.pontual",
  });
  assertEquals(report.estimatedMah, 45.6);
  assertEquals(report.durationMs, 5_400_000);
  assert(report.mahPerHour !== null);
  assertEquals(Math.round(report.mahPerHour * 10) / 10, 30.4);
  assertEquals(report.warnings.length, 0);
});

Deno.test("parseBatterystats warns and fails on ambiguous uid attribution", () => {
  const text = `Battery History (0% used, 1 used of 256KB, 1 strings):
  System starts: 0
Statistics since last charge:
  Estimated power use (mAh):
    Capacity: 4000, Computed drain: 100.0, actual drain: 100.0
    Uid u0a100: 90.0 ( cpu=40.0 )
    Uid u0a200: 45.6 ( cpu=18.2 )

  Time on battery: 1h 0m 0s 000ms (100.0%) realtime, 1h 0m 0s 000ms (100.0%) uptime
  Discharge: 2.5 percent

  u0a100:
    Proc com.spotnik.pontual:
      CPU: 1m 0s 0ms usr + 0m 0s 0ms krn

  u0a200:
    Proc com.spotnik.pontual:
      CPU: 2m 0s 0ms usr + 0m 0s 0ms krn
`;
  const report = parseBatterystats(text, {
    packageName: "com.spotnik.pontual",
  });
  assertEquals(report.estimatedMah, null);
  assert(report.warnings.some((w) => w.includes("multiple uid blocks")));
});

Deno.test("parseBatterystats returns null for uid-0-only attribution", async () => {
  const text = await Deno.readTextFile(
    new URL("./fixtures/batterystats-uid0only.txt", import.meta.url),
  );
  const report = parseBatterystats(text, {
    packageName: "com.spotnik.pontual",
  });
  assertEquals(report.estimatedMah, null);
  assert(
    report.warnings.some((w) => w.includes("unbound attribution")),
    "should warn about unbound attribution",
  );
});

Deno.test("parseBatterystats returns null for sibling .debug package", async () => {
  const text = await Deno.readTextFile(
    new URL("./fixtures/batterystats-debugonly.txt", import.meta.url),
  );
  const report = parseBatterystats(text, {
    packageName: "com.spotnik.pontual",
  });
  assertEquals(report.estimatedMah, null);
  assert(
    report.warnings.some((w) => w.includes("unbound attribution")),
    "should warn about unbound attribution",
  );
});

Deno.test("parseBatterystats rejects garbled input", () => {
  assertThrows(
    () =>
      parseBatterystats("this is not a valid dump\nrandom garbage\n{}[]", {
        packageName: "com.spotnik.pontual",
      }),
    Error,
    "does not look like",
  );
});

Deno.test("main returns nonzero for missing file and bad input", async () => {
  const missing = await main(["--file", "no-such-file.txt"]);
  assertEquals(missing, 1);

  const garbledPath = new URL("./fixtures/garbled.txt", import.meta.url)
    .pathname;
  const garbled = await main(["--file", garbledPath]);
  assertEquals(garbled, 1);

  const noFile = await main(["--package", "com.spotnik.pontual"]);
  assertEquals(noFile, 2);
});

Deno.test("main --json emits parseable report", async () => {
  const fixturePath = new URL(
    "./fixtures/batterystats-charged.txt",
    import.meta.url,
  ).pathname;
  const logs: string[] = [];
  const original = console.log;
  console.log = (...args: unknown[]) => {
    logs.push(args.map(String).join(" "));
  };
  try {
    const code = await main(["--file", fixturePath, "--json"]);
    assertEquals(code, 0);
  } finally {
    console.log = original;
  }
  const report = JSON.parse(logs.join("\n"));
  assertEquals(report.package, "com.spotnik.pontual");
  assertEquals(report.estimatedMah, 45.6);
  assertEquals(report.dischargePercent, 4.0);
  assertEquals(report.durationMs, 5_400_000);
  assert(Array.isArray(report.topWakelocks));
  assert(Array.isArray(report.topServices));
});
