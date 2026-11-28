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
